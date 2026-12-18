# Correr o projeto no Windows

No Windows, o caminho recomendado é o **WSL2** (Ubuntu dentro do Windows) com o **Docker Desktop**.
Assim, os comandos dos guias e os scripts funcionam tal como estão, sem traduções para PowerShell.

> Não correr os scripts no PowerShell nem no `cmd`: são scripts `bash`.

## 0. O que é preciso

- Windows 10 (22H2) ou Windows 11, com virtualização ativa na BIOS (normalmente já está).
- Espaço livre no disco `C:`:
  - cerca de **10 GB** para testar os modelos (`testar.sh`);
  - cerca de **30 GB** para também instalar o servidor CHAP.
- Pelo menos 8 GB de RAM (o Chronos-2 usa cerca de 2–3 GB).

## 1. Instalar o WSL2 e o Ubuntu

No **PowerShell como administrador**:

```powershell
wsl --install -d Ubuntu
```

Reiniciar o computador. Na primeira abertura do Ubuntu, criar um utilizador e uma palavra-passe.

## 2. Instalar o Docker Desktop

1. Descarregar e instalar o Docker Desktop: <https://www.docker.com/products/docker-desktop/>. Na instalação, manter a opção **Use WSL 2**.
2. Em **Settings → Resources → WSL integration**, ativar a integração com o **Ubuntu**, depois **Apply & restart**.
3. No terminal do Ubuntu, confirmar que funciona:

   ```bash
   docker run --rm hello-world
   ```

## 3. Instalar as ferramentas no Ubuntu

Todos os comandos daqui em diante correm no **terminal do Ubuntu**.

```bash
sudo apt update && sudo apt install -y git curl python3 openssl gh
```

```bash
curl -LsSf https://astral.sh/uv/install.sh | sh
```

Fechar e voltar a abrir o terminal, e depois:

```bash
uv tool install chap-core --python 3.13
```

```bash
chap --version
```

## 4. Descarregar este repositório

O repositório é privado, por isso é preciso entrar na conta do GitHub:

```bash
gh auth login
```

Clonar para dentro do Ubuntu (`~`), **não** para `/mnt/c/...`. Nas pastas do Windows tudo fica muito mais lento.

```bash
mkdir -p ~/chap && cd ~/chap
gh repo clone mvmmacamo2/chap-modelos-tot-mocambique Modelos
cd Modelos
```

A pasta `~/chap` fica com a organização que o guia espera: `Modelos/` (este repositório) e, mais tarde, `chap-local/` (o servidor CHAP).

## 5. Testar os modelos (sem servidor CHAP)

```bash
./scripts/testar.sh tudo
```

O script:

- constrói cada modelo como serviço chapkit;
- avalia-o com `chap eval` nos dados de exemplo (3 partições × 3 meses);
- no fim mostra uma tabela de comparação.

Testa quatro variantes: o template R, o Chronos-2 com clima, o Chronos-2 sem clima e o Chronos-Bolt.

Na primeira execução descarrega as imagens base, o PyTorch e os pesos do Chronos. Pode demorar 20–40 minutos.
Para testar só um modelo: `./scripts/testar.sh template` ou `./scripts/testar.sh chronos`.

Os resultados ficam em `teste_local/resultados/`. Para abrir a pasta no Explorador do Windows e ver os gráficos (`.html`):

```bash
explorer.exe teste_local/resultados
```

## 6. Instalar os modelos num CHAP local

1. Arrancar o servidor CHAP, a partir da pasta `Modelos/`. É o passo 1 do [guia](INSTALAR_CHAP_LOCAL.md):

   ```bash
   mkdir -p ../chap-local && cd ../chap-local
   git clone --depth 1 https://github.com/dhis2-chap/chap-core.git
   cd chap-core
   cp .env.example .env
   echo "SERVICEKIT_REGISTRATION_KEY=$(openssl rand -hex 32)" >> .env
   docker compose -f compose.ghcr.yml -p chap up -d
   cd ../../Modelos
   ```

   ```bash
   curl http://localhost:8000/health
   ```

2. Instalar os modelos. O script constrói o modelo, liga-o ao CHAP e cria o template e as configurações:

   ```bash
   ./scripts/instalar_no_chap.sh template
   ```

   ```bash
   ./scripts/instalar_no_chap.sh chronos
   ```

3. Testar uma avaliação pela API: passo 4 do [guia](INSTALAR_CHAP_LOCAL.md).

## Problemas frequentes

| Sintoma | Solução |
|---|---|
| `docker: command not found` no Ubuntu | Ativar a integração WSL do Ubuntu no Docker Desktop (passo 2) e reabrir o terminal |
| `Cannot connect to the Docker daemon` | Abrir o Docker Desktop e esperar que fique *running* |
| `$'\r': command not found` ao correr um script | O repositório foi clonado no Windows. Clonar de novo dentro do Ubuntu (passo 4) |
| Tudo muito lento | O repositório está em `/mnt/c/...`. Clonar para `~` |
| `chap: command not found` | Fechar e reabrir o terminal depois de instalar o uv; ou `source ~/.bashrc` |
| Disco `C:` cheio | Apagar imagens com `docker system prune -a`. Para o Windows recuperar o espaço, usar **Troubleshoot → Clean / Purge data** no Docker Desktop (apaga tudo o que está no Docker) |
| O CHAP não aceita o modelo depois de mudar o código | Aumentar `version` no `MLproject` e repetir `instalar_no_chap.sh` |
