FROM ghcr.io/dhis2-chap/chapkit-py-cli:latest
WORKDIR /work

# Dependências (PyTorch só CPU)
COPY pyproject.toml ./
RUN uv pip install --python /app/.venv/bin/python \
      --extra-index-url https://download.pytorch.org/whl/cpu --index-strategy unsafe-best-match \
      -r pyproject.toml

# Pesos dos dois modelos (opção modelo_hf) descarregados na construção:
# o servidor funciona sem internet
ENV HF_HOME=/opt/hf
RUN /app/.venv/bin/python -c "from huggingface_hub import snapshot_download; [snapshot_download(m) for m in ('amazon/chronos-2', 'amazon/chronos-bolt-small')]" \
    && chmod -R a+rX /opt/hf
ENV HF_HUB_OFFLINE=1

COPY . .

# Revisão do código reportada pelo serviço (o CHAP exige-a). Ver compose.yml.
ARG GIT_REVISION=""
ENV GIT_REVISION=${GIT_REVISION}
