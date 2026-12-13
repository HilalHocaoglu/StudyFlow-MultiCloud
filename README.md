# StudyFlow Multi-Cloud

StudyFlow is a small study planner. A student signs in with Microsoft Entra ID, saves and completes tasks, and attaches a private note file. An AWS S3 `ObjectCreated` event processes each upload, updates DynamoDB, and sends a custom event to Google Analytics 4 (GA4).

**Demo video (YouTube unlisted, 9:48):** [https://youtu.be/fjzKWrsLhm0](https://youtu.be/fjzKWrsLhm0)

> **Status (2026-12-13):** The Terraform bootstrap and StudyFlow application stack are deployed. The successful [PR #16 plan workflow #32](https://github.com/HilalHocaoglu/StudyFlow-MultiCloud/actions/runs/47794100262) passed frontend checks, API and event-function unit tests, both Terraform validations, and an actual read-only AWS Terraform plan. Merging that PR triggered the successful [main deployment workflow #16](https://github.com/HilalHocaoglu/StudyFlow-MultiCloud/actions/runs/47794393175), which applied AWS through GitHub OIDC and published Azure through Azure OIDC. End-to-end checks confirmed Microsoft Entra sign-in, DynamoDB persistence, completion/reopen, and an S3 ObjectCreated upload processed by Lambda. Live usage produced the custom GA4 Realtime events `task_created`, `task_completed`, `note_uploaded`, and `note_processed`. The rotated GA4 Measurement Protocol secret is stored as Parameter Store SecureString version 2. A targeted scan of Git revisions and blobs found no common cloud/API credential patterns; see the scope limit under Deliverables. The cost screenshots, [demo runbook](docs/demo-runbook.md), and unlisted [YouTube demo video (9:48)](https://youtu.be/fjzKWrsLhm0) are included.

## Architecture

```mermaid
flowchart LR
  U[Student browser] -->|Static website| AZ[Azure Blob static website]
  U -->|Sign-in and token| E[Microsoft Entra ID]
  U -->|Bearer token| GW[AWS API Gateway HTTP API<br/>JWT authorizer]
  GW --> L[AWS Lambda API]
  L --> DB[(DynamoDB on-demand)]
  L -->|Short-lived upload form| U
  U -->|Direct upload| S3[Private S3 bucket]
  S3 -->|ObjectCreated event| F[AWS Lambda processor]
  F --> DB
  PS[AWS SSM Parameter Store<br/>SecureString] -->|IAM-limited secret read| F
  F -->|note_processed| GA[Google Analytics 4]
  U -->|task_created, note_uploaded| GA
  GH[GitHub Actions] -->|OIDC| AWS[AWS deployment role]
  GH -->|OIDC, storage-only role| AZ
```

| Provider | Component | Why it is here |
|---|---|---|
| Azure | Static website in Blob Storage | Hosts the browser UI without an always-on server. |
| Microsoft | Entra ID application registrations | Provides Microsoft sign-in and scoped access tokens. |
| AWS | API Gateway HTTP API + Lambda | Runs the authenticated API per request and scales down when idle. |
| AWS | DynamoDB on-demand | Stores user-owned tasks without a continuously running database. |
| AWS | Private S3 bucket + event Lambda | Stores uploads privately and starts processing automatically on object creation. |
| AWS | Systems Manager Parameter Store `SecureString` | Stores the GA4 Measurement Protocol secret outside source code, app config, and Terraform state. |
| Google | GA4 | Receives browser and upload-processing custom events. |

The Azure-hosted browser calls the AWS API over HTTPS, so the providers exchange real application traffic. The API Gateway JWT authorizer validates the Entra issuer, audience, signature, expiry, and delegated scope before Lambda receives trusted identity claims. DynamoDB keys data by the verified tenant and user IDs.

GitHub Actions uses OIDC instead of stored cloud access keys. Because GitHub moved newly created repositories to immutable subject claims, the bootstrap trust policies include the repository owner and repository IDs; Terraform outputs both exact trusted subjects for review.

## Cost and safety

- A **USD 5 monthly budget alert exists in each cloud** and is managed through Terraform. AWS's alert is imported to avoid a duplicate; Azure sends email notifications to the approved account address at 85% actual and 100% forecast. Notification-only AWS Budgets and Azure Cost Management budgets/alerts have no direct fee. Alerts notify but do not cap spending. [AWS Budgets pricing](https://aws.amazon.com/aws-cost-management/aws-budgets/pricing/) · [Azure Cost Management pricing](https://azure.microsoft.com/en-us/pricing/details/cost-management/)
- Resources are serverless or on-demand: no VM, NAT gateway, Kubernetes cluster, or always-on database. The S3 upload bucket is private, uploads are capped at 2 MiB, objects expire after 14 days, and Lambda logs retain for 3 days.
- Expected demo scenario: one month, at most 20 students, 1,000 API calls, 20 uploads at the 2 MiB limit, and short static-site visits. The design target is **below USD 5 total** for this low-volume run; use both providers' current calculators and account billing/credit pages before applying. Static website hosting itself has no hosting fee, but Azure bills blob storage and operations; AWS API Gateway charges by use if the account's free offer/credits do not cover it. [Azure static website pricing](https://learn.microsoft.com/en-us/azure/storage/blobs/storage-blob-static-website) · [AWS API Gateway pricing](https://aws.amazon.com/api-gateway/pricing/)
- Keep the assignment below the **USD 30 project ceiling**. Eligibility for AWS free plans/credits and Azure student credits depends on this account; check the billing pages rather than assuming an offer applies. [AWS Free Tier details](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/free-tier.html)
- A USD 5 budget alert is not a spending cap. Do not deploy if the account's pricing, current credits, or available AWS plan is unclear; destroy the app stack after recording.
- **Observed cost snapshot (2026-12-07):** Azure Cost Analysis shows actual cost **below USD 0.01** and a **USD 0.91 forecast**. AWS Billing shows **USD 0.04** month-to-date and forecast, with **USD 159.95** credits remaining. At these displayed scopes, combined actual is below USD 0.05 and combined forecast is about USD 0.95. AWS is account-wide and Azure is billing-account scoped, so neither figure is an exact StudyFlow-only charge. Credits and free-plan eligibility are account-dependent; they do not guarantee future zero charges. The screenshots below are the portal evidence. The USD 5 alerts notify but do not cap spending.


### Cost evidence (portal screenshots, 2026-12-07)

Azure's billing-account view shows actual cost below USD 0.01 and a USD 0.91 month-end forecast:

![Azure Cost Analysis: actual below USD 0.01 and forecast USD 0.91](docs/evidence/cost/azure-cost-2026-12.png)

AWS's account-wide billing view shows USD 0.04 month-to-date and forecast, plus USD 159.95 in account credits:

![AWS Billing: current month and forecast USD 0.04, with credits remaining](docs/evidence/cost/aws-cost-2026-12.png)

The views use different billing scopes and may include unrelated account charges. They are a dated cost snapshot, not a billing guarantee.

### Azure subscription budget evidence

The Azure subscription budget is **USD 5 per month**. This portal screenshot shows **USD 0.00 evaluated spend**, a **USD 0.91 forecast**, an **85% actual-cost alert (USD 4)**, and a **100% forecast alert (USD 5)**. It documents the budget configuration; the cost screenshots above document actual account billing.

![Azure subscription budget and alert thresholds, December 2026](docs/evidence/budget/azure-budget-2026-12.png)

## Deploy

### 1. Bootstrap budgets and remote state

Use authenticated AWS and Azure CLI sessions. In `infra/bootstrap`, copy `terraform.tfvars.example` to the ignored `terraform.tfvars` and fill the subscription, tenant, and previously approved AWS account-contact email. Then review before applying:

```sh
cd infra/bootstrap
terraform init
terraform fmt -check -recursive
terraform validate
terraform import -var-file=terraform.tfvars aws_budgets_budget.monthly ACCOUNT_ID:studyflow-monthly-guardrail
terraform plan -var-file=terraform.tfvars -out=bootstrap.tfplan
terraform apply bootstrap.tfplan
```

Replace `ACCOUNT_ID` with the account number returned by `aws sts get-caller-identity`. The import tracks the existing AWS alert in Terraform; it must not be replaced. The plan creates the Azure budget before the Azure resource group, static site, Entra registrations, and OIDC identities, and then creates the private S3 state bucket. Verify both budgets in their portals. The bootstrap starts with local state because its S3 bucket does not exist yet. After the reviewed apply creates the bucket, copy `backend.tf.example` to ignored `backend.tf` and `backend.hcl.example` to ignored `backend.hcl`; set the bucket from `terraform output -raw state_bucket_name` and migrate local state:

```sh
cp backend.tf.example backend.tf
cp backend.hcl.example backend.hcl
terraform init -migrate-state -backend-config=backend.hcl
terraform state list
```

The generated backend files are ignored by Git. The application stack uses this remote S3 state from its first initialization.

Follow [the bootstrap README](infra/bootstrap/README.md) to set GitHub repository Variables and the `GA4_API_SECRET` repository Secret. Create a GA4 property and web stream in GA4; only the Measurement ID is public. If the Entra tenant blocks user consent, grant consent to the StudyFlow SPA's delegated API scope in Entra and record that manual action here.

### 2. Pull request plan and main deployment

The `Checks and Terraform plan` workflow runs frontend checks/build, Python unit tests, Terraform formatting/validation, and (after bootstrap variables exist) a read-only AWS Terraform plan on pull requests. The `Deploy StudyFlow` workflow uses GitHub OIDC on `main` to apply the AWS stack, write public browser configuration at build time, and upload the static files to Azure Blob Storage. Cloud access keys and the GA4 API secret are not committed.

### 3. Destroy the demo stack after the recording

After the video, run `terraform destroy` from `infra/terraform` with the deploy identity or an administrator session. Keep `infra/bootstrap` applied so the budget alerts and remote state survive. Check both providers' Cost Management pages and confirm the app resources are gone.

## Checks

```sh
cd app/web
npm ci
npm run check
npm run build
cd ../..
PYTHONPATH=app/api python3 -m unittest discover -s app/api/tests -v
PYTHONPATH=app/processor python3 -m unittest discover -s app/processor/tests -v
terraform fmt -check -recursive infra
```

CI also validates both Terraform stacks. [PR #16 plan workflow #32](https://github.com/HilalHocaoglu/StudyFlow-MultiCloud/actions/runs/47794100262) passed, including the actual read-only AWS Terraform plan. Its merge triggered the successful [deployment workflow #16](https://github.com/HilalHocaoglu/StudyFlow-MultiCloud/actions/runs/47794393175). End-to-end Entra sign-in, DynamoDB persistence, S3 upload processing, and GA4 event checks were verified against the deployed app.

## Deliverables

- **Repository:** this public repository includes the app code, Terraform, workflows, architecture, deploy instructions, cost estimate, and sole-student contribution. A targeted scan of 14 available Git revisions and 59 unique blobs found no common AWS/GitHub/Google credential patterns, private-key headers, or client-secret assignments; this does not rule out every arbitrary secret format.
- **Demo video (10 minutes maximum):** [StudyFlow Multi-Cloud Demo (YouTube unlisted, 9:48)](https://youtu.be/fjzKWrsLhm0), recorded following the [time-boxed demo runbook](docs/demo-runbook.md).
- **Actual cost screenshots:** captured from both provider portals and committed below. The screenshots preserve the original portal view and show the displayed period and cost values.
- **Manual actions and justification:** the pre-existing AWS USD 5 budget was imported into Terraform to avoid a duplicate. GitHub repository Variables/Secrets and the `terraform-plan` Environment hold the OIDC configuration and GA4 secret; only their names, never values, are shown in the recording. The GA4 property/web stream was created in Google Analytics. Entra sign-in and API access were tested successfully. The unlisted YouTube demo video link is published above.
- **Contributions:** Hilal is the sole student contributor; no team members are involved.

## Contributions

| Contributor | Contribution |
|---|---|
| Hilal (sole student contributor) | Project concept and requirements, cloud architecture, implementation, testing, documentation, and deployment, with Codex assistance. |
