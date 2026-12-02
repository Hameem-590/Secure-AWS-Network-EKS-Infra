ENV    ?= dev
TF_DIR := envs/$(ENV)
REGION ?= ap-south-1

.DEFAULT_GOAL := help
.PHONY: help bootstrap init plan apply destroy kubeconfig deploy-app verify fmt lint scan

help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

bootstrap: ## One-time: create the remote-state bucket
	terraform -chdir=bootstrap init
	terraform -chdir=bootstrap apply

init: ## terraform init with the S3 backend
	terraform -chdir=$(TF_DIR) init -backend-config=backend.hcl

plan: ## Plan changes and save the plan file
	terraform -chdir=$(TF_DIR) plan -out=tfplan

apply: ## Apply the saved plan
	terraform -chdir=$(TF_DIR) apply tfplan

destroy: ## Tear everything down (stops the hourly charges)
	-kubectl delete -k k8s --ignore-not-found
	terraform -chdir=$(TF_DIR) destroy

kubeconfig: ## Point kubectl at the cluster
	aws eks update-kubeconfig --region $(REGION) --name $$(terraform -chdir=$(TF_DIR) output -raw eks_cluster_name)

deploy-app: ## Deploy the sample workload and NetworkPolicies
	kubectl apply -k k8s
	kubectl -n app wait --for=condition=complete job/db-connectivity-check --timeout=180s
	kubectl -n app logs job/db-connectivity-check

verify: ## Run the post-deploy security and connectivity checks
	./scripts/verify.sh $(ENV) $(REGION)

fmt: ## Format all Terraform
	terraform fmt -recursive

lint: ## tflint across all modules
	tflint --init && tflint --recursive --config "$(CURDIR)/.tflint.hcl"

scan: ## Checkov security scan
	checkov -d . --config-file .checkov.yaml
