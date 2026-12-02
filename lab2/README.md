# ЛР 2. Docker Compose

Compose-проект из трёх сервисов с теми же практиками контейнеризации, что и в ЛР 1: веб-сервис со счётчиком посещений, одноразовый сервис подготовки данных и nginx перед приложением.

```
init  --(завершился с кодом 0)-->  app  --(стал healthy)-->  proxy  <-- localhost:8080
  \                                 /
   `---- общий том lab2-data ------'          все три в сети lab2-net
```

| Файл | Что это |
|------|---------|
| `docker-compose.yml` | описание сервисов, сети и тома |
| `.env` | все переменные окружения и настройки |
| `Dockerfile` | отдельный Dockerfile образа приложения, собирается compose автоматически |
| `.dockerignore` | что не отправлять в сборку |
| `app/app.py`, `app/requirements.txt` | код приложения и библиотеки |
| `nginx/default.conf.template` | настройки nginx, адрес приложения подставляется из `.env` |

Каждый файл подробно прокомментирован внутри. Этот README: краткая сводка.

## Запуск

```bash
docker compose up -d --build   # собрать образ и запустить
docker compose ps -a           # init: Exited (0), app и proxy: Up (healthy)
curl localhost:8080/           # Visits: 101
curl localhost:8080/           # Visits: 102
docker compose down            # удалить контейнеры и сеть, том остаётся
docker compose up -d
curl localhost:8080/           # Visits: 103, счётчик сохранился в томе
docker compose down -v         # удалить всё вместе с томом
```

## Сервисы

| Сервис | Контейнер | Образ | Что делает |
|--------|-----------|-------|------------|
| `init` | `lab2-init` | `lab2-app:1.0`, собирается из `Dockerfile` | Одноразовый. Если в томе нет файла счётчика, создаёт его со значением `COUNTER_START` из `.env`. Если есть, ничего не меняет. Завершается с кодом 0. |
| `app` | `lab2-app` | `lab2-app:1.0` | Flask-приложение под gunicorn на порту 5000. Наружу не открыт, доступен только из сети `lab2-net`. |
| `proxy` | `lab2-proxy` | `nginx:1.27-alpine` | Обратный прокси. Принимает запросы на порт 8080 компьютера и пересылает их в `lab2-app:5000`. |

## Как выполнены требования

| Требование | Где в `docker-compose.yml` |
|------------|----------------------------|
| 1 init + 2 app сервиса, работают в связке | `init` готовит файл в томе, `app` его читает и увеличивает, `proxy` пересылает запросы в `app` |
| Сборка образа из лежащего рядом Dockerfile с именем | `build: .` и `image: ${APP_IMAGE}` (`lab2-app:1.0`) у `init` и `app` |
| Жёсткое именование контейнеров | `container_name: lab2-init`, `lab2-app`, `lab2-proxy` |
| `depends_on` | `app` ждёт `service_completed_successfully` от `init`, `proxy` ждёт `service_healthy` от `app` |
| `volume` | именованный том `lab2-data` в `/data` у `init` и `app`; bind mount файла настроек nginx у `proxy` |
| Проброс порта наружу | `proxy`: `"${PROXY_PORT}:80"` (8080:80) |
| `command` / `entrypoint` | `init`: `entrypoint: ["/bin/sh", "-c"]` + `command` со скриптом; `app`: `command` с запуском gunicorn |
| `healthcheck` | `app`: запрос к `/health` из python; `proxy`: запрос через nginx к `/health` через `wget` |
| Все env в `.env` | у каждого сервиса `env_file: .env`, в самом compose только ссылки `${...}`; блоков `environment:` нет |
| Явная общая сеть | `networks: lab2-net` (bridge), к ней подключены все три сервиса |

Дополнительно: у `app` ограничены ресурсы (`deploy.resources.limits`: 0.5 CPU, 256 МБ), у `app` и `proxy` `restart: unless-stopped`, у `init` `restart: "no"`. Строки `version:` нет: современный Docker Compose её не использует и предупреждает, что она устарела.

Проверить итоговую конфигурацию с подставленными значениями из `.env`: `docker compose config`.

## Ответы на вопросы

### Можно ли ограничить CPU и память сервисов?

Да. Docker Compose может передать Docker верхние границы потребления ресурсов. В этом проекте приложению разрешено использовать не больше половины процессорного ядра и 256 МБ памяти:

```yaml
services:
  app:
    deploy:
      resources:
        limits:
          cpus: "0.50"
          memory: 256M
```

Ограничения реализуются механизмом cgroups в Linux. Если процесс пытается выйти за лимит памяти, Docker может завершить его с ошибкой OOM. Минимально гарантированные ресурсы задаются отдельно через `reservations`; это не то же самое, что верхняя граница.

Проверить фактические значения можно командами `docker stats lab2-app` или `docker inspect lab2-app --format "{{.HostConfig.Memory}} {{.HostConfig.NanoCpus}}"`. Итоговую конфигурацию удобно посмотреть через `docker compose config`. Поддержка отдельных параметров зависит от версии Compose и режима запуска, поэтому результат лучше проверять на своей версии Docker.

### Как запустить только один сервис?

Нужно указать имя сервиса после `up`. Например:

```bash
docker compose up -d app
```

В этом случае Compose также поднимет обязательный `init`, потому что `app` зависит от него. `proxy` запущен не будет.

Если зависимости запускать не нужно, используется `--no-deps`:

```bash
docker compose up -d --no-deps proxy
```

Такой вариант имеет смысл только когда `app` уже работает, иначе прокси не сможет передать ему запросы. Для одноразовой задачи можно выполнить сервис отдельно:

```bash
docker compose run --rm init
```

Ключ `--rm` удалит временный контейнер после завершения команды. Для уже созданного, но остановленного контейнера есть команда `docker compose start app`.
