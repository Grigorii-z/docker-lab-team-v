# docker-lab
Репозиторий с домашними работами по 4 лабам

| Лабораторная | Тема | Папка |
|---|---|---|
| ЛР 1 | Dockerfile: плохой и хороший, volume | [`lab1/`](lab1/) |
| ЛР 2 | Docker Compose: init, приложение, reverse proxy, volume, сеть | [`lab2/`](lab2/) |
## ЛР 2

В `lab2/` находится Compose-проект из трёх связанных сервисов:

- `init` одноразово инициализирует счётчик в общем volume;
- `app` запускает Flask-приложение под Gunicorn;
- `proxy` принимает запросы на `localhost:8080` и передаёт их приложению через общую сеть.

Запуск:

```bash
cd lab2
docker compose up -d --build
curl http://localhost:8080/
```
