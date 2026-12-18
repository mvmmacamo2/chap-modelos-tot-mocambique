"""Modelo CHAP baseado nos modelos Chronos (Amazon, Hugging Face).

Contrato CHAP:
    python main.py train   <train_data.csv> <model_file> [config.yml]
    python main.py predict <model_file> <historic_data.csv> <future_data.csv> <out_file.csv>

Os modelos Chronos são pré-treinados ("zero-shot"): não são ajustados aos nossos dados.
Para cada local, recebem o histórico de casos e prevêem os próximos períodos.

Opções (user_options no MLproject, chegam no config.yml):
  - modelo_hf:         "amazon/chronos-2" (por omissão) ou "amazon/chronos-bolt-small"
  - usar_covariaveis:  só para o Chronos-2. Usa rainfall e mean_temperature (passado e futuro).

Os modelos devolvem quantis; o CHAP quer amostras, por isso geramos N_AMOSTRAS amostras
por interpolação da função quantil (com extrapolação linear das caudas).
"""

import json
import os
import sys

import numpy as np
import pandas as pd

MODELO_POR_OMISSAO = os.environ.get("CHRONOS_MODEL", "amazon/chronos-2")
COVARIAVEIS = ["rainfall", "mean_temperature"]
N_AMOSTRAS = 100
SEMENTE = 20261223

# Quantis que cada família de modelo produz nativamente
NIVEIS_BOLT = [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9]
NIVEIS_CHRONOS2 = [0.01, 0.05] + [round(0.1 + 0.05 * i, 2) for i in range(17)] + [0.95, 0.99]


def ler_opcoes(config_path: str | None) -> dict:
    opcoes = {"modelo_hf": MODELO_POR_OMISSAO, "usar_covariaveis": True}
    if config_path and os.path.exists(config_path):
        import yaml

        with open(config_path) as f:
            cfg = yaml.safe_load(f) or {}
        valores = cfg.get("user_option_values", cfg)  # formato chap_core ou plano
        for k in opcoes:
            if valores.get(k) is not None:
                opcoes[k] = valores[k]
    if isinstance(opcoes["usar_covariaveis"], str):
        opcoes["usar_covariaveis"] = opcoes["usar_covariaveis"].lower() in ("true", "1", "sim", "yes")
    return opcoes


def e_chronos2(nome: str) -> bool:
    return "chronos-2" in nome


def train(train_path: str, model_path: str, config_path: str | None = None) -> None:
    # Nada a ajustar: o modelo já vem treinado. Guardamos só as opções usadas.
    df = pd.read_csv(train_path)
    opcoes = ler_opcoes(config_path)
    opcoes["n_linhas_treino"] = int(len(df))
    with open(model_path, "w") as f:
        json.dump(opcoes, f)
    print(f"Configuração guardada em {model_path}: {opcoes}")


def carregar_pipeline(nome: str):
    import torch
    from chronos import BaseChronosPipeline

    return BaseChronosPipeline.from_pretrained(nome, device_map="cpu", dtype=torch.float32)


def quantis_para_amostras(niveis: np.ndarray, valores: np.ndarray, rng: np.random.Generator) -> np.ndarray:
    """valores: (horizonte, n_quantis) -> amostras (horizonte, N_AMOSTRAS), não negativas."""
    u = rng.uniform(0.005, 0.995, size=N_AMOSTRAS)
    valores = np.sort(valores, axis=1)  # garante monotonia
    amostras = np.empty((valores.shape[0], N_AMOSTRAS))
    for h, q in enumerate(valores):
        x = np.interp(u, niveis, q)
        # caudas: extrapolação linear com o declive dos segmentos extremos
        inf, sup = u < niveis[0], u > niveis[-1]
        decl_inf = (q[1] - q[0]) / (niveis[1] - niveis[0])
        decl_sup = (q[-1] - q[-2]) / (niveis[-1] - niveis[-2])
        x[inf] = q[0] - decl_inf * (niveis[0] - u[inf])
        x[sup] = q[-1] + decl_sup * (u[sup] - niveis[-1])
        amostras[h] = x
    return np.clip(amostras, 0, None)


def completar(serie: pd.Series, valor_se_vazio: float) -> np.ndarray:
    """Preenche valores em falta de uma covariável (interpolação, depois extremos)."""
    s = serie.astype(float).interpolate(limit_direction="both")
    return s.fillna(valor_se_vazio).to_numpy()


def predict(model_path: str, historic_path: str, future_path: str, out_path: str) -> None:
    import torch

    with open(model_path) as f:
        opcoes = json.load(f)
    nome = opcoes["modelo_hf"]
    covs = []
    if e_chronos2(nome) and opcoes.get("usar_covariaveis", True):
        historico_cols = pd.read_csv(historic_path, nrows=0).columns
        futuro_cols = pd.read_csv(future_path, nrows=0).columns
        covs = [c for c in COVARIAVEIS if c in historico_cols and c in futuro_cols]

    historico = pd.read_csv(historic_path)
    futuro = pd.read_csv(future_path)
    historico["location"] = historico["location"].astype(str)
    futuro["location"] = futuro["location"].astype(str)
    medias = {c: float(historico[c].mean()) for c in covs}

    pipeline = carregar_pipeline(nome)
    niveis = NIVEIS_CHRONOS2 if e_chronos2(nome) else NIVEIS_BOLT
    rng = np.random.default_rng(SEMENTE)
    print(f"Modelo {nome}; covariáveis: {covs or 'nenhuma'}")

    locais = list(dict.fromkeys(futuro["location"]))
    entradas, periodos = [], []
    for loc in locais:
        h = historico[historico["location"] == loc].sort_values("time_period")
        f = futuro[futuro["location"] == loc].sort_values("time_period")
        casos = h["disease_cases"].to_numpy(dtype=float)  # NaN = valor em falta
        if len(casos) == 0 or np.all(np.isnan(casos)):
            casos = np.zeros(1)
            h = h.iloc[:0]
        periodos.append(list(f["time_period"]))
        if covs and len(h) == len(casos):
            entradas.append({
                "target": casos,
                "past_covariates": {c: completar(h[c], medias[c]) for c in covs},
                "future_covariates": {c: completar(f[c], medias[c]) for c in covs},
            })
        elif e_chronos2(nome):
            entradas.append({"target": casos})
        else:
            entradas.append(torch.tensor(casos, dtype=torch.float32))

    horizonte = max(len(p) for p in periodos)
    if covs:
        # As covariáveis futuras têm de ter o comprimento do horizonte: prever local a local
        quantis = []
        for e, p in zip(entradas, periodos):
            q, _ = pipeline.predict_quantiles([e], prediction_length=len(p), quantile_levels=niveis)
            quantis.append(q[0][0].numpy())
    else:
        q, _ = pipeline.predict_quantiles(entradas, prediction_length=horizonte, quantile_levels=niveis)
        # Chronos-2 devolve lista de (n_variaveis, h, q); Bolt devolve tensor (n, h, q)
        quantis = [x[0].numpy() if e_chronos2(nome) else x.numpy() for x in q]

    linhas = []
    for i, loc in enumerate(locais):
        amostras = quantis_para_amostras(np.array(niveis), quantis[i][: len(periodos[i])], rng)
        for j, tp in enumerate(periodos[i]):
            linha = {"time_period": tp, "location": loc}
            linha.update({f"sample_{k}": amostras[j, k] for k in range(N_AMOSTRAS)})
            linhas.append(linha)

    pd.DataFrame(linhas).to_csv(out_path, index=False)
    print(f"Previsões ({len(linhas)} linhas, {N_AMOSTRAS} amostras) guardadas em {out_path}")


if __name__ == "__main__":
    uso = ("Uso: python main.py train <train_data> <model> [config.yml] | "
           "predict <model> <historic_data> <future_data> <out_file>")
    if sys.argv[1:2] == ["train"] and len(sys.argv) in (4, 5):
        train(*sys.argv[2:])
    elif sys.argv[1:2] == ["predict"] and len(sys.argv) == 6:
        predict(*sys.argv[2:])
    else:
        sys.exit(uso)
