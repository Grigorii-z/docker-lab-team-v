# Лабораторная работа 4 | Kubernetes и Helm

В локальном кластере Kubernetes развёрнут JupyterLab с базой данных PostgreSQL. С помощью ноутбука в PostgreSQL создана тестовая таблица с тремя записями. **После пересоздания Pod базы данных сохранились все три записи и время их создания.**

Для создания кластера выбран kind (Kubernetes IN Docker), поскольку он позволяет запустить узел Kubernetes в контейнере через уже установленный Docker Desktop. Собственный образ JupyterLab загружен напрямую на узел командой `kind load docker-image` без публикации в реестре.

По рекомендации, озвученной на лекции, в рамках лабораторной работы дополнительно использован Helm. Его применение позволило объединить манифесты Kubernetes в единый чарт, параметризовать конфигурацию и продемонстрировать обновление и откат релиза.

В [ЛР 3](../lab3/) PostgreSQL хранил файлы внутри контейнера. В этой работе у базы и рабочей папки JupyterLab есть отдельные постоянные тома.

## Как связаны компоненты

В пространстве имён `lab4-helm` у каждого приложения есть свой [Service](helm/team-v-jupyter/templates/service.yaml) типа `ClusterIP`. Для доступа из браузера `kubectl port-forward` перенаправляет запросы с `127.0.0.1:8081` на порт `8888` сервиса `lab4-jupyter`. Код из ноутбука подключается к PostgreSQL внутри кластера по адресу `lab4-postgres:5432`. DNS-имя сервиса остаётся прежним при пересоздании Pod базы данных.

![Сервисы lab4-jupyter (8888/TCP) и lab4-postgres (5432/TCP) в FreeLens, оба в статусе Active](screenshots/00-services.png)

| Компонент | Настройки | Запуск и данные |
| --- | --- | --- |
| JupyterLab 4.4.10 | [ConfigMap](helm/team-v-jupyter/templates/jupyter-configmap.yaml) `lab4-jupyter` задаёт `PGHOST`, `PGDATABASE` и `PGUSER`. | [Deployment](helm/team-v-jupyter/templates/jupyter-deployment.yaml) запускает `workspace-init`, затем контейнер `jupyter` на порту `8888`. Рабочий том смонтирован в `/home/jovyan/work`. |
| PostgreSQL 16 | [ConfigMap](helm/team-v-jupyter/templates/postgres-configmap.yaml) `lab4-postgres` задаёт имя базы `POSTGRES_DB` и путь к данным `PGDATA`. | [Deployment](helm/team-v-jupyter/templates/postgres-deployment.yaml) запускает одну реплику `postgres:16-alpine`. Каталог `PGDATA` расположен на постоянном томе. |

Каждый Deployment получает переменные окружения через `envFrom` из собственной ConfigMap и своего [Secret](helm/team-v-jupyter/templates/secret.yaml).

- `lab4-postgres-secret` содержит пароль администратора `POSTGRES_PASSWORD` и пароль роли `notebook` для [инициализации базы](helm/team-v-jupyter/files/init.sql).
- `lab4-jupyter-secret` содержит токен `JUPYTER_TOKEN` и пароль роли `notebook` под именем `PGPASSWORD`. Эта роль может создавать таблицы в собственной схеме.

Helm генерирует пароль роли `notebook` один раз для обоих Secret. Пароль администратора доступен только PostgreSQL, а токен только JupyterLab. Стартовый ноутбук и SQL-скрипт подключены как файлы из отдельных ConfigMap `lab4-notebook` и `lab4-init-sql`.

Сервисы выбирают Pod по меткам `app.kubernetes.io/instance` и `app.kubernetes.io/component`. Дополнительные [метки](helm/team-v-jupyter/templates/_helpers.tpl) позволяют выбрать все ресурсы работы по `app.kubernetes.io/part-of=team-v-lab4` и определить, что ими управляет Helm.

## Запуск с нуля

Проверено на Windows с Docker Desktop, kind 0.33.0, Kubernetes 1.37.0 и Helm 4.3.x. Команды выполняются в PowerShell **из корня репозитория**. Для запуска нужны Docker Desktop в режиме Linux-контейнеров, `kind`, `kubectl` и `helm`.

### 1. Сборка образа и установка Helm-релиза

После запуска Docker Desktop выполнить [скрипт развёртывания](scripts/deploy-helm.ps1).

```powershell
./lab4/scripts/deploy-helm.ps1
```

Если `kind` или `helm` отсутствуют в `PATH`, пути к исполняемым файлам можно передать параметрами `-KindPath` и `-HelmPath`.

Скрипт собирает базовый образ из [Dockerfile ЛР 2](../lab2/Dockerfile). Затем [Dockerfile ЛР 4](helm/image/Dockerfile) добавляет драйвер `psycopg` и возвращает запуск от пользователя `jovyan`. Готовый образ `team-v-jupyter:lab4-db` загружается прямо в узел [кластера kind](kind.yaml). В манифесте указано `imagePullPolicy: Never`, поэтому образ должен быть на узле до запуска Pod.

После проверки `helm lint --strict` скрипт устанавливает или обновляет [Chart](helm/team-v-jupyter/) командой `helm upgrade --install`. Образы, лимиты ресурсов и размеры томов задаются в [values.yaml](helm/team-v-jupyter/values.yaml). Скрипт сохраняет отдельный файл `lab4/kubeconfig` для контекста `kind-lab4`.

### 2. Проверка ресурсов

```powershell
$env:KUBECONFIG = (Resolve-Path ./lab4/kubeconfig).Path
kubectl get nodes
kubectl -n lab4-helm get deploy,pod,svc,pvc,cm,secret -l app.kubernetes.io/part-of=team-v-lab4
kubectl -n lab4-helm logs deployment/lab4-jupyter -c workspace-init
./lab4/scripts/check.ps1
```

У каждого Deployment одна готовая реплика. Оба Pod перешли в состояние `1/1 Running`. [Скрипт проверки](scripts/check.ps1) проверяет разделение учётных данных, читает ноутбук через API Jupyter и подключается к базе из контейнера `jupyter`.

![Два Deployment в lab4-helm, у каждого одна доступная реплика](screenshots/02-deployments.png)

Для приложений созданы два [PersistentVolumeClaim](helm/team-v-jupyter/templates/pvc.yaml) по 1 ГиБ с режимом доступа `ReadWriteOnce`. Оба получили статус `Bound`. В обоих Deployment задана стратегия `Recreate`. При обновлении старый Pod завершается до запуска нового, который подключает прежний том.

![Тома lab4-jupyter и lab4-postgres в состоянии Bound](screenshots/01-pvc.png)

### 3. Инициализация рабочей папки

Init-контейнер `workspace-init` читает [postgres.ipynb](helm/team-v-jupyter/files/postgres.ipynb) из ConfigMap, смонтированной в `/demo`. Если в `/work` ещё нет такого файла, контейнер копирует его туда. Это тот же том, который основной контейнер видит в `/home/jovyan/work`. При повторном запуске изменения пользователя сохраняются.

В FreeLens у `workspace-init` видны оба подключения томов и результат `Completed` с кодом выхода `0`.

![Init-контейнер workspace-init, образ и подключённые тома](screenshots/03-workspace-init.png)

### 4. Пробы контейнеров

| Проба JupyterLab | Что проверяет | Действие kubelet |
| --- | --- | --- |
| `startupProbe` | TCP-порт 8888 каждые 5 секунд, до 60 неудач подряд | Даёт приложению до пяти минут на запуск. До первого успеха остальные пробы не выполняются. |
| `livenessProbe` | TCP-порт 8888 каждые 10 секунд | После трёх ошибок подряд перезапускает контейнер. |
| `readinessProbe` | HTTP-запрос к `/login` каждые 5 секунд с заголовком `Host: localhost` | После трёх ошибок подряд снимает готовность Pod. Service перестаёт направлять к нему новые запросы. |

У PostgreSQL готовность проверяет `pg_isready` на порту 5432. Выполнение SQL-запроса с учётными данными роли `notebook` проверяется отдельно.

На снимке показаны пробы JupyterLab в ревизии 4. В ревизии 5 способ передачи переменных изменён на `envFrom`, настройки проб остались прежними.

![Настройки трёх проб JupyterLab в ревизии 4](screenshots/04-jupyter-probes.png)

## Проверка сохранности данных

В отдельном окне PowerShell из корня репозитория запустить [проброс порта](scripts/open-helm.ps1) и оставить окно открытым.

```powershell
./lab4/scripts/open-helm.ps1
```

Открыть [postgres.ipynb в JupyterLab](http://127.0.0.1:8081/lab/tree/postgres.ipynb). Для входа использовать значение `JUPYTER_TOKEN` из файла `lab4/helm/secret.local.yaml`, который создаёт скрипт. Локальные секреты и kubeconfig исключены из Git через [.gitignore](.gitignore).

### До пересоздания Pod

Выполнить первые три раздела ноутбука и оставить ядро запущенным. Первый запрос подтвердил подключение к базе `lab4` от имени `notebook` через Service `lab4-postgres`.

![Подключение из JupyterLab к PostgreSQL на порту 5432](screenshots/cropped/05a-connection.png)

В таблицу `notebook.test_data` записаны строки `test-1`, `test-2` и `test-3`. Условие `ON CONFLICT (id) DO NOTHING` позволяет повторить ячейку без дубликатов и изменения времени создания строк.

<details>
<summary>Создание таблицы и запись трёх строк</summary>

![Команды CREATE TABLE и INSERT в JupyterLab](screenshots/cropped/05b-insert.png)

</details>

После повторного подключения выполнен запрос с сортировкой по `id`. Результат сохранён в переменной `before`. Функция `pg_postmaster_start_time()` вернула время запуска сервера.

![Время старта PostgreSQL до эксперимента и три строки с отметками времени](screenshots/cropped/05c-select.png)

### После пересоздания Pod

Выполнить команду во втором терминале.

```powershell
./lab4/scripts/check.ps1 -RestartPostgres
```

Скрипт читает таблицу из Pod JupyterLab, вычисляет SHA-256 по значениям всех трёх столбцов, запускает `kubectl rollout restart deployment/lab4-postgres` и дожидается готовности новой реплики. Затем повторяет запрос и сравнивает контрольные суммы.

Когда скрипт завершится, выполнить **только последнюю ячейку** ноутбука. Так в памяти ядра останутся строки, прочитанные до перезапуска.

| Показатель | До | После |
| --- | --- | --- |
| Pod PostgreSQL | `lab4-postgres-667bd89699-plqbf` | `lab4-postgres-7684dbd5f7-jsxlp` |
| Время запуска PostgreSQL, UTC | 13.12.2026 10:59:11 | 13.12.2026 11:01:03 |
| Количество строк | 3 | 3 |
| Время создания строк, UTC | 11:00:20.767338 | 11:00:20.767338 |

![Проверка из того же ядра JupyterLab после перезапуска PostgreSQL](screenshots/cropped/05d-persistence.png)

Имя Pod и время запуска PostgreSQL изменились. Контрольные суммы совпали, сравнение `before == after` прошло успешно. Новый Pod подключил прежний том `lab4-postgres`, поэтому таблицу и данные повторно создавать не пришлось.

## Обновление и откат через Helm

История релиза проверена в терминале с тем же `KUBECONFIG`.

```powershell
helm list -n lab4-helm
helm history lab4 -n lab4-helm
```

| Ревизия | Версия Chart | Результат |
| --- | --- | --- |
| 1 | `0.1.0` | Установлен релиз `lab4` с лимитом CPU JupyterLab `500m`. |
| 2 | `0.1.0` | При `helm upgrade` указан параметр `--set jupyter.resources.limits.cpu=750m`. В Deployment подтверждён новый лимит CPU `750m`. |
| 3 | `0.1.0` | Откат к первой ревизии через `helm rollback` вернул лимит `500m`. |
| 4 | `0.2.0` | Установлена версия с ноутбуком `postgres.ipynb` и базой `lab4`. |
| 5 | `0.3.0` | Для каждого приложения выделен свой Secret. Оба Deployment переведены на `envFrom`. Статус релиза – `deployed`. |

Проверка после обновления и отката в ревизиях 2 и 3 показала, что содержимое рабочего ноутбука и значения Secret сохранились. Перед переходом на ревизию 4 на существующем томе создана база `lab4` со схемой `notebook`. PostgreSQL выполняет скрипты из `/docker-entrypoint-initdb.d` только при инициализации пустого каталога данных.

![Релиз lab4 в FreeLens, ревизия 4, версия Chart 0.2.0 и параметры приложений](screenshots/06-helm-release.png)

### Проверка ревизии 5

При обновлении с версии `0.2.0` функция Helm `lookup` прочитала токен и оба пароля из прежнего Secret `lab4-credentials`. После обновления в кластере остались два Secret приложения. Проверить источники переменных окружения без вывода значений можно командой

```powershell
kubectl -n lab4-helm get deploy -o 'custom-columns=DEPLOYMENT:.metadata.name,CONFIGMAP:.spec.template.spec.containers[0].envFrom[0].configMapRef.name,SECRET:.spec.template.spec.containers[0].envFrom[1].secretRef.name'
```

```text
DEPLOYMENT      CONFIGMAP       SECRET
lab4-jupyter    lab4-jupyter    lab4-jupyter-secret
lab4-postgres   lab4-postgres   lab4-postgres-secret
```

После пересоздания обоих Pod сохранились токен и оба пароля. Контрольные суммы файла `postgres.ipynb` и трёх строк таблицы совпали с исходными. Из JupyterLab выполнен запрос к базе `lab4` от имени `notebook`.

Установка версии `0.3.0` с нуля проверена на отдельном релизе с пустыми томами. Helm создал ревизию 1. При инициализации PostgreSQL автоматически созданы база `lab4`, роль и схема `notebook`. Из стартового ноутбука успешно записаны и прочитаны три строки.
