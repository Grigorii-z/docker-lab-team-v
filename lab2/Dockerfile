# Образ приложения из ЛР 1: фиксированная версия Python, JupyterLab и запуск без root
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    JUPYTER_CONFIG_DIR=/home/jovyan/.jupyter

RUN pip install --no-cache-dir jupyterlab==4.4.10 \
    && useradd --create-home --uid 1000 jovyan \
    && mkdir -p /home/jovyan/work \
    && chown -R jovyan:jovyan /home/jovyan

USER jovyan
WORKDIR /home/jovyan/work

# Рабочая область подключается в Compose как именованный volume.
VOLUME /home/jovyan/work

EXPOSE 8888

# Токен передаётся через окружение Compose. Проверка не изменяет файлы.
HEALTHCHECK --interval=10s --timeout=3s --start-period=10s --retries=5 \
    CMD python -c "import os, urllib.request; urllib.request.urlopen('http://127.0.0.1:8888/lab?token=' + os.environ.get('JUPYTER_TOKEN', ''), timeout=2)"

CMD ["jupyter", "lab", "--ip=0.0.0.0", "--no-browser"]
