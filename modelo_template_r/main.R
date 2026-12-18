# Modelo template CHAP em R
#
# Contrato CHAP:
#   Rscript main.R train   <train_data.csv> <model_file>
#   Rscript main.R predict <model_file> <historic_data.csv> <future_data.csv> <out_file.csv>
#
# Entrada (CSV): time_period (YYYY-MM ou YYYY-Wnn), location, disease_cases,
#                e covariáveis (rainfall, mean_temperature, population, ...).
# Saída do predict (CSV): time_period, location, sample_0 ... sample_99
#                (cada coluna sample_i é uma amostra da distribuição prevista).
#
# Modelo: regressão binomial negativa (MASS::glm.nb)
#   casos ~ local + sazonalidade (mês/semana) + chuva + temperatura + offset(log(população))
# >>> Substituir as funções ajustar_modelo() e prever_media() pela lógica do modelo do INS. <<<

suppressPackageStartupMessages(library(MASS))

N_AMOSTRAS <- 100
COVARIAVEIS_CANDIDATAS <- c("rainfall", "mean_temperature")

# ---------------------------------------------------------------------------
# Preparação dos dados
# ---------------------------------------------------------------------------

# Extrai o mês (1-12) ou a semana (1-53) de time_period: "2024-03" -> 3, "2024-W12" -> 12
sazonalidade <- function(time_period) {
  parte <- sub("^[0-9]{4}-?", "", as.character(time_period))
  as.integer(sub("^W", "", parte))
}

preparar <- function(df, info) {
  df$location <- as.character(df$location)
  df$sazon <- factor(sazonalidade(df$time_period), levels = info$niveis_sazon)
  df$location <- factor(df$location, levels = info$locais)
  for (v in info$covariaveis) {
    df[[v]][is.na(df[[v]])] <- info$medias[[v]]
  }
  if (info$usa_populacao) {
    df$population[is.na(df$population) | df$population <= 0] <- info$pop_media
  }
  df
}

formula_modelo <- function(info) {
  termos <- c("location", "sazon", info$covariaveis)
  if (length(levels(factor(info$locais))) < 2) termos <- setdiff(termos, "location")
  f <- paste("disease_cases ~", paste(termos, collapse = " + "))
  if (info$usa_populacao) f <- paste(f, "+ offset(log(population))")
  as.formula(f)
}

# ---------------------------------------------------------------------------
# Modelo (substituir pela lógica do INS)
# ---------------------------------------------------------------------------

ajustar_modelo <- function(df, info) {
  f <- formula_modelo(info)
  ajuste <- tryCatch(
    glm.nb(f, data = df),
    error = function(e) {
      message("glm.nb falhou (", conditionMessage(e), "); a usar Poisson.")
      NULL
    }
  )
  if (is.null(ajuste)) {
    ajuste <- glm(f, data = df, family = poisson())
    ajuste$theta <- Inf
  }
  ajuste
}

prever_media <- function(ajuste, df) {
  as.numeric(predict(ajuste, newdata = df, type = "response"))
}

# ---------------------------------------------------------------------------
# Comandos train / predict
# ---------------------------------------------------------------------------

train <- function(train_path, model_path) {
  df <- read.csv(train_path, stringsAsFactors = FALSE)
  df <- df[!is.na(df$disease_cases), ]

  covs <- intersect(COVARIAVEIS_CANDIDATAS, names(df))
  usa_pop <- "population" %in% names(df) && any(df$population > 0, na.rm = TRUE)
  info <- list(
    covariaveis   = covs,
    medias        = lapply(df[covs], function(x) mean(x, na.rm = TRUE)),
    locais        = sort(unique(as.character(df$location))),
    niveis_sazon  = sort(unique(sazonalidade(df$time_period))),
    usa_populacao = usa_pop,
    pop_media     = if (usa_pop) mean(df$population[df$population > 0], na.rm = TRUE) else NA
  )

  df <- preparar(df, info)
  ajuste <- ajustar_modelo(df, info)

  saveRDS(list(ajuste = ajuste, info = info), model_path)
  message("Modelo treinado com ", nrow(df), " linhas e guardado em ", model_path)
}

predict_cmd <- function(model_path, historic_path, future_path, out_path) {
  obj <- readRDS(model_path)
  info <- obj$info
  futuro <- read.csv(future_path, stringsAsFactors = FALSE)
  # historic_data não é usado por este modelo simples; modelos com desfasamentos
  # (lags) de casos ou de clima devem lê-lo aqui:
  # historico <- read.csv(historic_path, stringsAsFactors = FALSE)

  df <- preparar(futuro, info)
  mu <- prever_media(obj$ajuste, df)
  mu[is.na(mu)] <- 0   # locais ou períodos que o modelo não conhece

  theta <- obj$ajuste$theta
  amostras <- sapply(seq_len(N_AMOSTRAS), function(i) {
    if (is.finite(theta)) rnbinom(length(mu), size = theta, mu = mu) else rpois(length(mu), mu)
  })
  amostras <- matrix(amostras, nrow = length(mu))
  colnames(amostras) <- paste0("sample_", seq_len(N_AMOSTRAS) - 1)

  saida <- data.frame(time_period = futuro$time_period,
                      location = futuro$location,
                      amostras, check.names = FALSE)
  write.csv(saida, out_path, row.names = FALSE)
  message("Previsões (", nrow(saida), " linhas, ", N_AMOSTRAS, " amostras) guardadas em ", out_path)
}

# ---------------------------------------------------------------------------
# Linha de comandos
# ---------------------------------------------------------------------------

args <- commandArgs(trailingOnly = TRUE)
uso <- "Uso: Rscript main.R train <train_data> <model> | predict <model> <historic_data> <future_data> <out_file>"

if (length(args) < 1) stop(uso)
set.seed(20261223)

if (args[1] == "train" && length(args) == 3) {
  train(args[2], args[3])
} else if (args[1] == "predict" && length(args) == 5) {
  predict_cmd(args[2], args[3], args[4], args[5])
} else {
  stop(uso)
}
