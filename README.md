## Как устроена лаборатория и что где настраивается

Этот репозиторий — локальная DevSecOps-лаборатория на Docker Compose: GitLab (SCM+CI), GitLab Runner (исполнитель job), Vault (секреты) и Nexus (артефакты + Docker proxy/cache). Всё поднимается одинаково на WSL/VPS — переносится вместе с `compose` и `data/*`.

---

# 1) Сервисы и порты (на хосте)

- **GitLab UI / API**: `http://localhost:8080`
- **GitLab SSH**: `ssh://localhost:2222`
- **Vault UI / API**: `http://localhost:8200`
- **Nexus UI**: `http://localhost:8081`
- **Nexus Docker Group (registry proxy/cache)**: `http://localhost:5000`

> Внутри docker-сети `lab_net` сервисы общаются по именам контейнеров, а наружу выходят через порты хоста.

---

# 2) Где что прописано в инфраструктуре

## 2.1 `.env` (в корне репозитория)
Тут лежат значения, которые читает `docker compose`:
- `GITLAB_EXTERNAL_URL=http://localhost:8080`
- `GITLAB_HTTP_PORT=8080`
- `GITLAB_SSH_PORT=2222`
- `VAULT_PORT=8200`
- и т.д.

**Зачем:** один файл — один источник “какие порты/хостнеймы/пароли” для поднятия всей лабки.

## 2.2 `ops/compose/compose.yml`
Это схема инфраструктуры (GitLab/Vault/Runner/Nexus):
- `volumes` → `data/*` чтобы данные не терялись при пересоздании контейнеров
- `networks` → общая сеть `lab_net`
- `ports` → проброс наружу (8080/8081/5000 и т.д.)

---

# 3) GitLab Runner — что делает и как связан с GitLab

Runner — это агент, который:
1) опрашивает GitLab (“есть ли job?”)
2) когда job появилась — запускает контейнер с нужным `image`
3) выполняет `script` из `.gitlab-ci.yml`
4) отдаёт логи/артефакты обратно в GitLab

У нас runner использует:
- `executor = docker`
- подключен `/var/run/docker.sock` → значит контейнер runner управляет **хостовым Docker daemon’ом** (WSL/Docker Desktop)

**Важно:** образы для job тянет хостовый Docker. Поэтому registry должен быть доступен именно ему.

---

# 4) Nexus — что делает в этой лабе

## 4.1 RAW repository
Простейшее хранилище файлов (артефактов):
- CI может заливать `build-info.json`, архивы, конфиги и т.п.

## 4.2 Docker Group на `:5000`
Это “единая точка входа” для Docker:
- `docker-hub` (proxy) — тянет с Docker Hub и кеширует
- (опционально) `docker-hosted` — приватный registry для push
- `docker-group` — объединяет их в один endpoint (удобно в CI)

**Особенность Docker Hub:** официальный `alpine` на самом деле `library/alpine`:
- ✅ `localhost:5000/library/alpine:3.20`

---

# 5) Какие CI variables нужны и где их указывать

Открываешь в GitLab проекте:  
**Settings → CI/CD → Variables**

## 5.1 Для Docker proxy (pull образов)
- `NEXUS_DOCKER_PROXY = localhost:5000`

И в `.gitlab-ci.yml`:
```yaml
image: "${NEXUS_DOCKER_PROXY}/library/alpine:3.20"
```

**Почему `localhost`?**  
Потому что docker executor тянет image через **хостовый Docker**, а ему стабильнее ходить на `localhost:5000` (порт проброшен из Nexus контейнера на хост).

## 5.2 Для RAW публикации (upload файлов из job)
- `NEXUS_BASE_URL = http://lab_nexus:8081` *(если `curl` выполняется внутри job-контейнера в сети `lab_net`)*
- `NEXUS_RAW_REPO = raw-ci` *(имя твоего raw репо)*
- `NEXUS_USER = <service_user>`
- `NEXUS_PASS = <service_password>`

**Почему `lab_nexus:8081`?**  
Потому что `curl` выполняется внутри job-контейнера, который подключён к `lab_net`, и там `lab_nexus` доступен по DNS сети.

---

# 6) Что происходит в `.gitlab-ci.yml` (логика)

Типовой пайплайн:
1) `test` — проверка/линтер/hello
2) `build` — сборка артефакта
3) `publish` — публикация:
   - в Nexus RAW (файл/метаданные)
   - далее (следующий шаг) — push docker image в `docker-hosted`

**Ключевые идеи:**
- `image:` задаёт окружение job (контейнер)
- `variables:` дают конфиги/секреты без хардкода в репо
- `artifacts:` передают файлы между job’ами и сохраняют результат

---

# 7) Перенос на VPS без боли

Чтобы перенести всё на другую машину:
- копируешь репозиторий
- копируешь папку `data/*` (если хочешь сохранить состояние GitLab/Nexus/Vault)
- правишь `.env` (внешние порты/домен)
- запускаешь: `docker compose up -d`

---

# 8) Мини-чеклист “что должно работать”

- GitLab открывается: `http://localhost:8080`
- Nexus UI: `http://localhost:8081`
- Registry endpoint отвечает:
```bash
curl -I http://localhost:5000/v2/ | head -n 1
```
- Pull через Nexus:
```bash
docker pull localhost:5000/library/alpine:3.20
```
- Pipeline стартует job с образом из Nexus:
```yaml
image: "localhost:5000/library/alpine:3.20"
```
- Job может upload в RAW (используя `NEXUS_*` variables)
