# Лабораторная работа  3 | Kubernetes

В локальном кластере Minikube развёрнут Nextcloud с PostgreSQL. Вход под учётной записью администратора проверен через браузер и API. При пересоздании PostgreSQL без постоянного тома число таблиц в тестовой базе изменилось **с 131 до 0**. Ниже приведены команды запуска и результаты эксперимента.

<img width="3042" height="1780" alt="image" src="https://github.com/user-attachments/assets/1f368a8c-75ef-4880-a80c-d4f1139dc0a5" />

## Как связаны компоненты

Браузер подключается через туннель Minikube к Service `nextcloud`. Сервис выбирает Pod по метке `app: nextcloud` и направляет запрос на порт 80. Nextcloud находит базу по DNS-имени `postgres-service` в том же пространстве имён и подключается по TCP на порт 5432.

| Компонент | Настройки | Запуск и сеть |
| --- | --- | --- |
| PostgreSQL 14 | [ConfigMap](manifests/postgres/configmap.yaml) задаёт `POSTGRES_DB=nextcloud`. [Secret](manifests/postgres/secret.example.yaml) содержит `POSTGRES_USER` и `POSTGRES_PASSWORD`. | [Deployment](manifests/postgres/deployment.yaml) запускает одну реплику. [Service](manifests/postgres/service.yaml) типа `ClusterIP` доступен внутри кластера. |
| Nextcloud | [ConfigMap](manifests/nextcloud/configmap.yaml) задаёт адрес и имя базы, имя администратора, доверенные домены и параметры запуска. [Secret](manifests/nextcloud/secret.example.yaml) содержит логин и пароль для подключения к PostgreSQL и отдельный пароль администратора Nextcloud. | [Deployment](manifests/nextcloud/deployment.yaml) получает переменные через `envFrom` из `nextcloud-configmap` и `nextcloud-secret`. [Service](manifests/nextcloud/service.yaml) типа `NodePort` открывает веб-интерфейс. |

Был выбран `ClusterIP`, поскольку к БД подключается только Nextcloud внутри кластера. У каждого приложения свои ConfigMap и Secret. Значение `POSTGRES_DB` в обеих ConfigMap совпадает. При смене учётных данных PostgreSQL соответствующие значения нужно обновить в обоих Secret.

## Запуск с нуля

Проверено на macOS с Apple Silicon, Docker Desktop, Minikube 1.39.0 и Kubernetes 1.37.0. Образ `nextcloud:stable-apache` при проверке установил Nextcloud 34.0.6.

### 1. Подготовка кластера

Запустить Docker Desktop. В терминале из корня репозитория перейти в папку лабораторной и выполнить команды.

```bash
cd lab3
brew install minikube kubectl
minikube start --driver=docker
kubectl --context=minikube get nodes
kubectl --context=minikube get pods -A
```

Узел `minikube` должен перейти в состояние `Ready`. Для основной установки используется пространство имён `default`.

```bash
k() { kubectl --context=minikube --namespace=default "$@"; }
```

### 2. Подготовка локальных паролей

```bash
umask 077
cp -n manifests/postgres/secret.example.yaml manifests/postgres/secret.local.yaml
cp -n manifests/nextcloud/secret.example.yaml manifests/nextcloud/secret.local.yaml
```

В `manifests/postgres/secret.local.yaml` задать `POSTGRES_USER` и `POSTGRES_PASSWORD`. В `manifests/nextcloud/secret.local.yaml` указать те же два ключа с теми же значениями и отдельный `NEXTCLOUD_ADMIN_PASSWORD`. Если локальный Secret Nextcloud уже существует, `cp -n` его сохранит. В этом случае добавить в его `stringData` оба ключа PostgreSQL, сохранив текущий пароль администратора. Локальные секреты исключены из Git через [.gitignore](.gitignore).



### 3. Запуск PostgreSQL

```bash
k apply -f manifests/postgres/configmap.yaml -f manifests/postgres/secret.local.yaml
k get configmap postgres-configmap
k describe secret postgres-secret
k apply -f manifests/postgres/service.yaml -f manifests/postgres/deployment.yaml
k rollout status deployment/postgres --timeout=300s
k exec deployment/postgres -- sh -c 'pg_isready -h postgres-service -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
```

Перед следующим шагом дождаться `accepting connections`. Если база ещё инициализируется, повторить последнюю команду.

<img width="868" height="234" alt="image" src="https://github.com/user-attachments/assets/fce1e969-3906-4b28-bb42-ecbe94f01670" />


### 4. Запуск Nextcloud

```bash
k apply -f manifests/nextcloud/configmap.yaml -f manifests/nextcloud/secret.local.yaml
k apply -f manifests/nextcloud/service.yaml -f manifests/nextcloud/deployment.yaml
k rollout status deployment/nextcloud --timeout=360s
k get pods,services
k describe deployment nextcloud
k exec deployment/nextcloud -- su -s /bin/sh www-data -c 'php occ status'
minikube service nextcloud --namespace=default --url
```

Открыть URL в браузере. На macOS с Docker-драйвером оставить терминал с туннелем открытым. Логин — `grigorii`, пароль находится в `manifests/nextcloud/secret.local.yaml`.

## Проверки Nextcloud

| Проба | Что проверяет | Что делает kubelet |
| --- | --- | --- |
| `startupProbe` | TCP-порт 80 каждые 5 секунд, до 60 неудач подряд | Даёт приложению около пяти минут на первую установку. До успеха остальные пробы не запускаются. |
| `livenessProbe` | TCP-порт 80 каждые 10 секунд | После трёх ошибок подряд перезапускает контейнер. |
| `readinessProbe` | HTTP-запрос к `/status.php` с заголовком `Host: localhost` каждые 5 секунд | После трёх ошибок подряд снимает готовность Pod. Service перестаёт направлять к нему обычные новые подключения. |

При первой установке стартовая проба трижды получила отказ в соединении, затем прошла. Метрики kubelet подтвердили успех Liveness и Readiness. Оба Pod показали `1/1 Running` с нулём перезапусков. Команда `occ status` подтвердила завершение установки. Аутентифицированный запрос к `/ocs/v2.php/cloud/user?format=json` вернул HTTP 200 и учётную запись администратора.

TCP-проба подтверждает доступность порта Apache. HTTP-проба проверяет код ответа, не анализируя JSON. Поэтому дополнительно проверен вход с учётными данными.

## Ответы на дополнительные вопросы

### Важен ли порядок применения манифестов?

Да, для предсказуемого запуска. API Kubernetes может принять Deployment до создания зависимостей. Если обязательных ConfigMap или Secret из `envFrom` ещё нет, kubelet не сможет запустить контейнер. После появления зависимостей он повторит попытку. Service можно создать до Pod. Его список адресов заполнится, когда появятся подходящие готовые Pod.

В лабораторной были сначала созданы настройки и секреты, затем Service и Deployment PostgreSQL. После проверки подключения запущен Nextcloud.

### Что произойдёт при масштабировании PostgreSQL с одной реплики до нуля и обратно?

Для проверки использована временная копия обоих приложений в отдельном namespace с независимыми паролями. Порядок действий воспроизводит [скрипт эксперимента](scripts/check-scale.sh). Он создаёт новый namespace в контексте `minikube`, разворачивает туда те же манифесты, проверяет БД и HTTP, затем удаляет только временную копию.

```bash
bash scripts/check-scale.sh
```

| Этап | PostgreSQL | Результат для Nextcloud |
| --- | --- | --- |
| До масштабирования | 1 Pod, 131 таблица | Страница входа и запрос с учётными данными вернули HTTP 200. |
| 0 реплик | Старый Pod удалён. Service сохранился, список адресов пуст. | Запрос к `/login` превысил тайм-аут 12 секунд, API вернул HTTP 500. |
| Снова 1 реплика | Новый Pod готов, в базе 0 таблиц | Страница входа и запрос с прежними учётными данными вернули HTTP 500. |

В обоих запусках результат повторился. Во втором запуске Pod PostgreSQL с суффиксом `h65k7` сменился на `5pkh2`. Pod Nextcloud с суффиксом `9lk2b` остался прежним, но его готовность изменилась с `1/1` на `0/1`.

ReplicaSet создал новый Pod по шаблону Deployment. Старые файлы PostgreSQL находились в удалённом контейнере. Новый экземпляр получил прежние переменные окружения и создал пустую базу. Имя Service сохранилось, но в базе уже нет схемы Nextcloud и учётных записей. Сам Pod Nextcloud продолжил использовать конфигурацию установленного приложения.
