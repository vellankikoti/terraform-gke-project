.PHONY: help init-dev init-staging init-prod plan-dev plan-staging plan-prod apply-dev apply-staging apply-prod destroy-dev destroy-staging destroy-prod fmt validate lint security-scan cost-estimate validate-all pre-commit-install

SHELL := /bin/bash
TERRAFORM_DIR := terraform
ENV_DIR := $(TERRAFORM_DIR)/environments

help: ## Show this help
	@echo "Terraform GKE Project - Available targets:"
	@echo ""
	@echo "  Environment Management:"
	@echo "    init-{env}     - Initialize Terraform for environment (dev/staging/prod)"
	@echo "    plan-{env}     - Plan changes for environment"
	@echo "    apply-{env}    - Apply changes for environment"
	@echo "    destroy-{env}  - Destroy environment resources"
	@echo ""
	@echo "  Code Quality:"
	@echo "    fmt            - Format all Terraform files"
	@echo "    validate       - Validate all environments"
	@echo "    lint           - Run tflint on all environments"
	@echo "    security-scan  - Run tfsec and checkov"
	@echo "    validate-all   - Run fmt + validate + lint"
	@echo ""
	@echo "  Utilities:"
	@echo "    cost-estimate  - Run Infracost for all environments"
	@echo "    pre-commit-install - Install pre-commit hooks"

define ENV_template
init-$(1):
	cd $(ENV_DIR)/$(1) && terraform init

plan-$(1):
	cd $(ENV_DIR)/$(1) && terraform plan -out=$(1).tfplan

apply-$(1):
	@if [ "$(1)" = "prod" ]; then \
		echo "WARNING: You are about to apply changes to PRODUCTION!"; \
		read -p "Type 'yes' to confirm: " confirm && [ "$$$$confirm" = "yes" ] || exit 1; \
	fi
	cd $(ENV_DIR)/$(1) && terraform apply $(1).tfplan

destroy-$(1):
	@if [ "$(1)" = "prod" ]; then \
		echo "DANGER: You are about to DESTROY PRODUCTION!"; \
		read -p "Type 'destroy-prod' to confirm: " confirm && [ "$$$$confirm" = "destroy-prod" ] || exit 1; \
	fi
	cd $(ENV_DIR)/$(1) && terraform destroy
endef

$(foreach env,dev staging prod,$(eval $(call ENV_template,$(env))))

fmt:
	terraform fmt -recursive $(TERRAFORM_DIR)

validate:
	@for env in dev staging prod; do \
		echo "=== Validating $$env ==="; \
		cd $(ENV_DIR)/$$env && terraform validate && cd - > /dev/null; \
	done

lint:
	@for env in dev staging prod; do \
		echo "=== Linting $$env ==="; \
		cd $(ENV_DIR)/$$env && tflint && cd - > /dev/null; \
	done

security-scan:
	tfsec $(TERRAFORM_DIR)
	checkov -d $(TERRAFORM_DIR)

cost-estimate:
	@for env in dev staging prod; do \
		echo "=== Cost estimate for $$env ==="; \
		infracost breakdown --path $(ENV_DIR)/$$env; \
	done

validate-all: fmt validate lint

pre-commit-install:
	pre-commit install
