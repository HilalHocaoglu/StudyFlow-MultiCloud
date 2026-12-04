# Terraform bootstrap (Part 1)

This is the only stack that sets up cost guardrails and CI identities. It creates a USD 5 monthly alert in both accounts first, then a private AWS remote-state bucket, the Azure static website and Entra registrations, and narrowly scoped GitHub OIDC roles. The application stack is separate and creates AWS API, database, upload storage, event function, and the GA4 secret parameter.

## Before applying

1. Sign in to the AWS and Azure CLIs with an administrator identity. Verify the accounts with `aws sts get-caller-identity` and `az account show`.
2. Check the AWS account has the approved account-contact email available for budget notifications. Copy `terraform.tfvars.example` to `terraform.tfvars`, fill the Azure subscription and tenant IDs, and use that approved AWS contact email. This local file is ignored by Git.
3. The Azure identity must be allowed to create a subscription budget, resource group, Storage account, Entra app registrations, service principals, and a role assignment scoped to the Storage account. GitHub receives only `Storage Blob Data Contributor` on the static site account; it cannot manage the Azure subscription or Entra apps.
4. Check the AWS account's current free-tier/credit eligibility. A budget sends warnings and never stops charges. Do not continue if the account's pricing or credits are unclear.

## Initialize, review and apply

The AWS account already has the required `studyflow-monthly-guardrail` budget: USD 5 per month, with actual-cost alerts at 85% and 100%, a forecast alert at 100%, and a verified email recipient. This alert was set up before the Terraform bootstrap so cost monitoring existed before project resources. Import it into Terraform instead of creating a duplicate. The Azure subscription budget is created by Terraform as the first Azure resource. Both budgets are explicit dependencies for later resources in their respective clouds. The first run uses temporary local state only because the remote bucket does not exist yet.

```sh
terraform init
terraform fmt -check -recursive
terraform validate
terraform import -var-file=terraform.tfvars aws_budgets_budget.monthly ACCOUNT_ID:studyflow-monthly-guardrail
terraform plan -var-file=terraform.tfvars -out=bootstrap.tfplan
terraform apply bootstrap.tfplan
```

Replace `ACCOUNT_ID` with the account number returned by `aws sts get-caller-identity`. Review the plan before applying: the AWS budget should be imported with no replacement, while the Azure plan should create its USD 5 budget before the resource group, low-cost LRS static site, Entra app registrations, and GitHub OIDC identities. The private versioned S3 state bucket depends on the imported AWS budget. The Azure deploy identity is scoped to the web Storage account; AWS plan and deploy identities trust only this repository's pull-request and `main` subjects respectively. Stop if the plan proposes deleting/replacing the existing budget or changing its recipient unexpectedly.

Terraform documents the `AccountID:BudgetName` import format for AWS budgets in the [AWS provider resource reference](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/budgets_budget#import).

The first run uses Terraform's local backend because the remote bucket does not exist yet. After the reviewed bootstrap apply creates the bucket, enable the S3 backend and migrate the state created above. The S3 backend uses encryption, public-access blocking, versioning and S3 lock files. Copy both examples to their ignored local filenames, set the bucket in `backend.hcl` from `terraform output -raw state_bucket_name`, then migrate:

```sh
cp backend.tf.example backend.tf
cp backend.hcl.example backend.hcl
terraform init -migrate-state -backend-config=backend.hcl
terraform state list
```

The generated `backend.tf` and `backend.hcl` are ignored by Git. Do not use `terraform init -backend=false` before importing the existing budget: skipping backend initialization prevents stateful commands such as `terraform import` from running.

Keep both the budget alerts and state bucket after destroying the demo stack. The state bucket has `prevent_destroy` protection.

## GitHub repository configuration

After bootstrap, add these repository **Variables** (they are public configuration, not credentials):

| Variable | Value |
|---|---|
| `AWS_REGION` | `terraform output -raw state_bucket_region` |
| `AWS_PLAN_ROLE_ARN` | `terraform output -raw aws_plan_role_arn` |
| `AWS_DEPLOY_ROLE_ARN` | `terraform output -raw aws_deploy_role_arn` |
| `TF_STATE_BUCKET` | `terraform output -raw state_bucket_name` |
| `AZURE_CLIENT_ID` | `terraform output -raw azure_deploy_client_id` |
| `AZURE_SUBSCRIPTION_ID` | `terraform output -raw azure_subscription_id` |
| `AZURE_TENANT_ID` | `terraform output -raw azure_tenant_id` |
| `AZURE_STORAGE_ACCOUNT` | `terraform output -raw azure_storage_account_name` |
| `WEB_ORIGIN` | `terraform output -raw azure_static_website_origin` |
| `ENTRA_API_CLIENT_ID` | `terraform output -raw entra_api_client_id` |
| `ENTRA_API_IDENTIFIER_URI` | `terraform output -raw entra_api_identifier_uri` |
| `ENTRA_API_SCOPE` | `terraform output -raw entra_api_scope` |
| `ENTRA_SPA_CLIENT_ID` | `terraform output -raw entra_spa_client_id` |
| `GA4_MEASUREMENT_ID` | GA4 web stream Measurement ID (`G-...`) |
| `GA4_API_SECRET_VERSION` | Optional integer; increase after rotating the GA4 API secret (default `1`). |

Add the GA4 Measurement Protocol API secret as the GitHub **Secret** `GA4_API_SECRET`. Do not put it in Terraform variables files, source code, workflow text, or browser configuration. It is passed to Terraform as an ephemeral write-only value and stored in AWS Systems Manager Parameter Store `SecureString`.

Create a GitHub Environment named `terraform-plan` and require a team maintainer to approve deployments to it. Pull-request plan jobs use that protected environment and a read-only AWS role; untrusted fork pull requests run checks but do not receive cloud credentials. Main-branch deployment uses a separate OIDC role.

## Cleanup

After recording, destroy only `infra/terraform` to remove the demo API, table, upload bucket, Lambdas and parameter. Keep `infra/bootstrap` applied so budgets and remote state remain. If the assignment is finished permanently, export/retain the state first and remove the bootstrap stack deliberately; the remote bucket is protected against accidental deletion.

## Exam answers

1. **EN:** Why is bootstrap separate from the application stack?  
   **TR:** Bootstrap neden uygulama yığınından ayrı?  
   **Answer:** It creates budgets and remote state first, so later resources and CI use shared protected state and have cost alerts already active.
2. **EN:** Why does GitHub have no Azure Contributor role?  
   **TR:** GitHub neden Azure Contributor rolü almıyor?  
   **Answer:** CI only uploads static files, so its identity receives storage data access on that one account; Terraform keeps Azure control-plane changes local to bootstrap.
3. **EN:** Does the USD 5 budget cap spending?  
   **TR:** 5 USD bütçe harcamayı sınırlar mı?  
   **Answer:** No. It sends alerts. We also use low-volume serverless services and destroy the demo stack after recording.
