# DigiScanner Web — Plataforma DevOps End-to-End en Kubernetes

Despliegue integral de **DigiScanner Web** (aplicación Flutter Web para gestión de mazos e inventario de Digimon Card Game) aplicando prácticas de Ingeniería DevOps, Infraestructura como Código (IaC), entrega continua sin interrupción (Blue-Green) y observabilidad completa.

## Arquitectura End-to-End

```mermaid
flowchart TB
    subgraph DEV["1. Desarrollo y Control de Versiones"]
        CODE["Codigo Flutter Web + IaC + Manifiestos K8s"] --> GIT["Repositorio GitHub (rama main)"]
    end

    subgraph CICD["2. Pipeline CI/CD (GitHub Actions)"]
        GIT --> CI["Job 1: Quality Gates\n(flutter analyze, flutter test,\nterraform validate, kubeconform)"]
        CI --> BUILD["Job 2: Build Multi-Stage\n(Docker Buildx -> nginx-unprivileged)"]
        BUILD --> GHCR[("GitHub Container Registry\nghcr.io/azulpin/digiscanner-web")]
        BUILD --> CD["Job 3: Entrega Continua\n(blue-green-deploy.sh + Auto-Rollback)"]
    end

    subgraph IAC["3. Infraestructura como Codigo (Terraform)"]
        TF["Modulos VPC + EKS\n(Subnets Publicas/Privadas, NAT, SG)"] -.-> K8S
    end

    subgraph K8S["4. Cluster Kubernetes (Namespaces: digiscanner y monitoring)"]
        ING["NGINX Ingress Controller\n(digiscanner.local / preview.digiscanner.local)"]
        SVC_ACT["Service: digiscanner-active"]
        SVC_PRV["Service: digiscanner-preview"]

        subgraph BLUE["Deployment Blue (2 Replicas Activas)"]
            POD_B["Pod: digiscanner-web (:8080)\n+ sidecar nginx-exporter (:9113)"]
        end

        subgraph GREEN["Deployment Green (Standby / Nueva Version)"]
            POD_G["Pod: digiscanner-web (:8080)\n+ sidecar nginx-exporter (:9113)"]
        end

        ING --> SVC_ACT
        ING --> SVC_PRV
        SVC_ACT ==> POD_B
        SVC_PRV -.-> POD_G
    end

    subgraph OBS["5. Observabilidad Full Stack (Namespace: monitoring)"]
        OTEL["OpenTelemetry Collector\n(:4317 gRPC / :4318 HTTP / :8889 Prom)"]
        PROM["Prometheus + Alert Rules\n(Scraping + cAdvisor + 4 Alertas)"]
        PROMTAIL["Promtail (DaemonSet)"]
        LOKI["Loki (Agregacion de Logs)"]
        GRAF["Grafana\n(Dashboard Provisionado como Codigo)"]

        POD_B -- "Metricas :9113" --> OTEL
        OTEL --> PROM
        POD_B -- "Metricas y cAdvisor" --> PROM
        POD_B -- "stdout / stderr" --> PROMTAIL
        PROMTAIL --> LOKI
        PROM --> GRAF
        LOKI --> GRAF
    end

    GHCR --> CD
    CD -- "1. Despliega y verifica /health\n2. Conmuta selector o Rollback" --> K8S
```

## Estructura del Repositorio

```text
├── .github/workflows/devops_k8s.yml   # Pipeline CI/CD completo
├── digimon_scanner/                   # Codigo fuente Flutter Web, Dockerfile y nginx.conf
├── docker-compose.yml                 # Entorno local de validacion de contenedor
├── k8s/                               # Manifiestos Kubernetes y Blue-Green
│   └── monitoring/                    # Stack OTel, Prometheus, Loki, Promtail y Grafana
├── scripts/blue-green-deploy.sh       # Automatizacion Blue-Green + Rollback
└── terraform/                         # Infraestructura como Codigo (VPC + EKS)
```