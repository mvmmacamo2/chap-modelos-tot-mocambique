FROM ghcr.io/dhis2-chap/chapkit-r-cli:latest
WORKDIR /work
COPY .Rprofile renv.lock ./
COPY renv/ renv/
RUN Rscript -e "renv::restore(prompt = FALSE)"
COPY . .

# Revisão do código reportada pelo serviço (o CHAP exige-a). Ver compose.yml.
ARG GIT_REVISION=""
ENV GIT_REVISION=${GIT_REVISION}
