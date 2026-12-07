# Лабораторная работа 2. Docker Compose

## Задача

Собрать проект из нескольких контейнеров на основе образа из первой
лабораторной работы. В ЛР1 был подготовлен образ с Jupyter Lab. В этой работе
он запускается через Docker Compose, а рабочая папка подключается как
именованный том.

## Состав проекта

В проекте работают три сервиса:

| Сервис | Что делает |
|---|---|
| `workspace-init` | Одноразово создаёт `README.md` в рабочей папке, если том пустой. После этого завершается. |
| `jupyter` | Запускает Jupyter Lab от пользователя `jovyan`. Сервис доступен только внутри Docker-сети на порту 8888. |
| `proxy` | Nginx принимает запросы на порту 8080 и передаёт их в Jupyter Lab. В конфигурации включена передача WebSocket-соединений, которые используются ядрами ноутбуков и терминалами. |

Порядок запуска задаётся зависимостями:

```text
workspace-init -> jupyter -> proxy
```

Сначала `jupyter` ждёт успешного завершения `workspace-init`. Затем `proxy`
ждёт, пока healthcheck Jupyter Lab не перейдёт в состояние `healthy`.
Все контейнеры подключены к сети `team-v-lab2-net`. `workspace-init` и `jupyter`
используют общий том `lab2-notebooks`, поэтому файлы рабочей папки не пропадают
при пересоздании контейнера.

## Файлы

- `Dockerfile` — образ Jupyter Lab на основе `python:3.12-slim`. Jupyter Lab
  устанавливается в фиксированной версии и запускается без root.
- `docker-compose.yml` — сервисы, зависимости, сеть, volume, healthcheck и
  проброс порта.
- `.env` — имена образов, адрес и порт приложения, токен Jupyter и порт Nginx.
  Файл подключается к сервисам через `env_file`.
- `nginx/default.conf.template` — reverse proxy для Jupyter Lab.
- `.dockerignore` — файлы, которые не отправляются в контекст сборки.

## Запуск

Команды выполняются из каталога `lab2`:

```bash
docker compose up -d --build
docker compose ps -a
```

После запуска Jupyter Lab доступен по адресу:

```text
http://localhost:8080/lab?token=team-v-local
```

Проверить ответ через Nginx можно командой:

```bash
curl -I 'http://localhost:8080/lab?token=team-v-local'
```

Ожидаемый результат — HTTP 200. В `docker compose ps -a` сервисы должны иметь
следующие состояния: `workspace-init` — `Exited (0)`, `jupyter` — `Up (healthy)`,
`proxy` — `Up (healthy)`.

Остановить контейнеры, оставив рабочие файлы:

```bash
docker compose down
```

Удалить контейнеры и том с рабочими файлами:

```bash
docker compose down -v
```

## Как выполнены требования задания

| Требование | Реализация |
|---|---|
| Один `init` и минимум два связанных сервиса | `workspace-init`, `jupyter` и `proxy` описаны в `docker-compose.yml`. |
| Сборка образа из Dockerfile и имя образа | У `workspace-init` и `jupyter` указаны `build: .` и `image: ${APP_IMAGE}`. |
| Фиксированные имена контейнеров | `lab2-workspace-init`, `lab2-jupyter`, `team-v-lab2-proxy`. |
| Зависимости сервисов | `jupyter` ждёт `workspace-init`, а `proxy` ждёт healthy-состояния `jupyter`. |
| Volume | Том `lab2-notebooks` подключён к `/home/jovyan/work` у `workspace-init` и `jupyter`. |
| Внешний порт | Nginx публикует `${PROXY_PORT}:80`; по умолчанию это `8080:80`. |
| `command` и `entrypoint` | `workspace-init` использует `entrypoint` и `command`, Jupyter запускается через `command`. |
| Healthcheck | Проверяется страница Jupyter Lab и цепочка через Nginx. |
| Переменные окружения в `.env` | Все сервисы подключают `.env` через `env_file`; значения в Compose подставляются из этого файла. |
| Общая сеть | Все сервисы подключены к `lab2-net`, физическое имя сети — `team-v-lab2-net`. |

Проверить итоговую конфигурацию после подстановки переменных можно так:

```bash
docker compose config
```

## Ответы на вопросы

### Можно ли ограничивать ресурсы сервисов?

Да. Для сервиса можно задать верхние пределы CPU и памяти в разделе
`deploy.resources.limits`. В этом проекте для `jupyter` установлены такие
ограничения:

```yaml
deploy:
  resources:
    limits:
      cpus: "0.50"
      memory: 512M
```

Это означает, что контейнер может использовать не более половины CPU и 512 МБ
оперативной памяти. Ограничения реализуются Docker через cgroups. Посмотреть
фактический лимит и потребление можно командами `docker stats lab2-jupyter` и
`docker inspect lab2-jupyter`.

Также в `deploy.resources` можно задать `reservations` — минимально требуемые
ресурсы. Это не заменяет `limits`: `limits` задаёт верхнюю границу, а
`reservations` — запрос на гарантированный минимум. Поддержку параметров лучше
проверять на используемой версии Docker Compose.

### Как запустить только один сервис?

Имя нужного сервиса указывается в конце команды. Например:

```bash
docker compose up -d jupyter
```

В этом случае Compose также запустит обязательный `workspace-init`, потому что
`jupyter` зависит от него, но `proxy` запущен не будет.

Если зависимости запускать не нужно, используется ключ `--no-deps`:

```bash
docker compose up -d --no-deps jupyter
```

Такой вариант подходит, если volume уже подготовлен и остальные необходимые
сервисы работают. Аналогично можно запустить только Nginx:

```bash
docker compose up -d --no-deps proxy
```
