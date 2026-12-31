pipeline {
    agent any

    options {
        timestamps()
        timeout(time: 30, unit: 'MINUTES')
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '20'))
    }

    triggers { githubPush() }

    environment {
        // DOCKERHUB_REPO (user/app) and K8S_HOST are Jenkins global variables.
        IMAGE_TAG = "${env.GIT_COMMIT.take(12)}"
        DOCKER_CONFIG = "${env.WORKSPACE}@tmp/docker"
    }

    stages {
        stage('Secrets and IaC scan') {
            steps {
                sh '''
                    trivy fs --scanners secret,misconfig --severity HIGH,CRITICAL \
                      --exit-code 1 --no-progress .
                '''
            }
        }

        stage('Maven build and test') {
            steps { sh 'mvn -B -ntp clean verify' }
            post { always { junit allowEmptyResults: true, testResults: 'target/surefire-reports/*.xml' } }
        }

        stage('SonarQube analysis') {
            steps {
                withSonarQubeEnv('sonarqube') {
                    sh 'mvn -B -ntp org.sonarsource.scanner.maven:sonar-maven-plugin:5.1.0.4751:sonar'
                }
            }
        }

        stage('Quality gate') {
            steps {
                timeout(time: 5, unit: 'MINUTES') {
                    waitForQualityGate abortPipeline: true
                }
            }
        }

        stage('Docker build') {
            steps { sh 'docker build --pull -t "$DOCKERHUB_REPO:$IMAGE_TAG" .' }
        }

        stage('Image scan and SBOM') {
            steps {
                sh '''
                    mkdir -p reports
                    trivy image --format cyclonedx --output reports/sbom.cdx.json "$DOCKERHUB_REPO:$IMAGE_TAG"
                    trivy image --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed \
                      --exit-code 1 --no-progress "$DOCKERHUB_REPO:$IMAGE_TAG"
                '''
            }
            post { always { archiveArtifacts artifacts: 'reports/*', allowEmptyArchive: true } }
        }

        stage('Push image') {
            when { expression { env.GIT_BRANCH?.endsWith('main') } }
            steps {
                withCredentials([usernamePassword(credentialsId: 'dockerhub',
                        usernameVariable: 'DH_USER', passwordVariable: 'DH_TOKEN')]) {
                    sh '''
                        echo "$DH_TOKEN" | docker login -u "$DH_USER" --password-stdin
                        docker push "$DOCKERHUB_REPO:$IMAGE_TAG"
                    '''
                }
                script {
                    env.IMAGE_REF = sh(returnStdout: true, script:
                        'docker image inspect --format "{{index .RepoDigests 0}}" "$DOCKERHUB_REPO:$IMAGE_TAG"').trim()
                }
            }
        }

        stage('Deploy with Ansible') {
            when { expression { env.GIT_BRANCH?.endsWith('main') } }
            steps {
                withCredentials([
                    sshUserPrivateKey(credentialsId: 'k8s-ssh', keyFileVariable: 'SSH_KEY'),
                    file(credentialsId: 'k8s-known-hosts', variable: 'KNOWN_HOSTS')
                ]) {
                    sh '''
                        cd ansible
                        ansible-playbook deploy.yml \
                          -i "$K8S_HOST," -u deploy --private-key "$SSH_KEY" \
                          --ssh-common-args "-o UserKnownHostsFile=$KNOWN_HOSTS -o StrictHostKeyChecking=yes" \
                          -e image_ref="$IMAGE_REF"
                    '''
                }
            }
        }
    }

    post {
        always {
            sh 'docker logout || true; docker image rm "$DOCKERHUB_REPO:$IMAGE_TAG" || true'
            cleanWs()
        }
    }
}
