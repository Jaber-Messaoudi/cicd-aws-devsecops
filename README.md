# CI/CD DevSecOps sur AWS EC2

GitHub → Jenkins → Maven → SonarQube → Trivy → Docker Hub → Ansible → Minikube (5 pods, NodePort 30080).

| Serveur | Type | Rôle |
|---|---|---|
| ci | t3.large | Jenkins, Maven, Docker, Trivy, Ansible |
| sonar | t3.medium | SonarQube + PostgreSQL |
| k8s | t3.large | Minikube |

Ces instances et leurs IP publiques sont **facturées**. `terraform destroy` supprime tout.

## Prérequis

Compte AWS, Terraform ≥ 1.10, AWS CLI + plugin Session Manager, Ansible (collection `ansible.posix`), compte Docker Hub, bucket S3 privé et versionné pour l'état Terraform.

## 1. Infrastructure

```bash
ssh-keygen -t ed25519 -f ~/.ssh/cicd_admin
ssh-keygen -t ed25519 -f ~/.ssh/cicd_deploy -N ""   # clé de Jenkins
cd terraform
cp terraform.tfvars.example terraform.tfvars
cp backend.hcl.example backend.hcl
terraform init -backend-config=backend.hcl
terraform plan -out tfplan && terraform apply tfplan
```

## 2. Configuration des serveurs

```bash
cd ../ansible
cp inventory/hosts.example.yml inventory/hosts.yml   # IDs : terraform output instance_ids
export SONAR_DB_PASSWORD="$(openssl rand -hex 24)"   # à conserver
export DEPLOY_PUBLIC_KEY="$(cat ~/.ssh/cicd_deploy.pub)"
ansible-galaxy collection install ansible.posix
ansible-playbook -i inventory/hosts.yml site.yml
```

## 3. Accès aux interfaces (tunnel SSM, rien d'exposé)

```bash
aws ssm start-session --target <ID_CI> --document-name AWS-StartPortForwardingSession \
  --parameters portNumber=8080,localPortNumber=8080
aws ssm start-session --target <ID_SONAR> --document-name AWS-StartPortForwardingSession \
  --parameters portNumber=9000,localPortNumber=9000
```

## 4. SonarQube (http://localhost:9000)

1. Changer immédiatement le mot de passe `admin`.
2. Créer un token d'analyse.
3. Ajouter un webhook : `http://<IP_PRIVEE_CI>:8080/sonarqube-webhook/`.

## 5. Jenkins (http://localhost:8080)

Mot de passe initial : `/var/lib/jenkins/secrets/initialAdminPassword` sur le serveur ci.

- Plugins : Pipeline, Git, GitHub, Credentials Binding, SSH Credentials, SonarQube Scanner, JUnit, Timestamper, Workspace Cleanup.
- Variables globales : `DOCKERHUB_REPO` (ex. `moncompte/hello-app`), `K8S_HOST` (IP privée k8s).
- Serveur SonarQube nommé `sonarqube` : `http://<IP_PRIVEE_SONAR>:9000` + token.
- Credentials :
  - `dockerhub` : identifiant + **access token**
  - `k8s-ssh` : utilisateur `deploy`, clé `~/.ssh/cicd_deploy`
  - `k8s-known-hosts` : fichier contenant la clé d'hôte du serveur k8s. Relevez-la par la session SSM (`cat /etc/ssh/ssh_host_ed25519_key.pub`) et préfixez-la par son IP privée.
- Job « Pipeline from SCM » sur ce dépôt, branche `main`.

Le dépôt Docker Hub doit être public, ou ajoutez un `imagePullSecret`.

## 6. Webhook GitHub

Settings → Webhooks : URL `terraform output webhook_url`, type JSON, événement push, avec un **secret** identique à celui configuré dans Jenkins (System → GitHub).

## Contrôles de sécurité

- Scan secrets et IaC, tests, quality gate SonarQube, scan d'image, SBOM CycloneDX
- Déploiement par digest, rollback automatique
- Image distroless non-root, système de fichiers en lecture seule, Pod Security `restricted`, NetworkPolicy
- Compte de déploiement limité à un namespace
- IMDSv2, disques chiffrés, administration par SSM

## Limites connues avant une vraie production

- **Webhook en HTTP** : ajoutez un nom de domaine et du TLS (ALB + ACM).
- **Build sur le contrôleur Jenkins**, dont l'utilisateur est dans le groupe `docker` (équivalent root) : utilisez des agents éphémères.
- **Minikube** est un cluster mono-nœud : passez à EKS.
- Sous-réseau public et sortie réseau ouverte : sous-réseaux privés + NAT.
- Images de base référencées par tag : à épingler par digest.
- Ajouter signature d'image (cosign), sauvegardes PostgreSQL et Jenkins, supervision.
