# StudyFlow-MultiCloud

StudyFlow is a small study planner. Students sign in with Microsoft Entra ID, save tasks, and attach private notes to a task. An S3 object-created event processes each upload and updates its task record.

> **Project status:** initial implementation is in progress. The AWS/Azure resources, remote Terraform state, CI/CD workflow, cost screenshots, and demo recording are not complete yet. No application cloud resources have been deployed.

## Architecture

```mermaid
flowchart LR
    B[Student browser] -->|Static site| AZ[Azure Blob static website]
    B -->|Sign in / access token| ENTRA[Microsoft Entra ID]
    B -->|Bearer token + task API| GW[AWS API Gateway HTTP API]
    GW -->|JWT validation| L[AWS Lambda API]
    L --> DB[(DynamoDB)]
    L -->|Short-lived signed form| B
    B -->|Direct upload| S3[Private S3 bucket]
    S3 -->|ObjectCreated event| EVT[AWS Lambda processor]
    EVT --> DB
    EVT -->|SecureString read| SSM[AWS Systems Manager Parameter Store]
    EVT -->|note_processed| GA[Google Analytics 4]
    B -->|task_created / note_uploaded| GA
```

## Cloud placement

| Provider | Component | Reason |
|---|---|---|
| Azure | Blob Storage static website | Serves the browser app without an always-on server. |
| Microsoft | Entra ID app registration | Provides Microsoft sign-in and access tokens for the API. |
| AWS | API Gateway HTTP API + Lambda | Runs the API per request and validates Entra JWTs at the gateway. |
| AWS | DynamoDB on-demand | Stores each user's tasks without a continuously running database. |
| AWS | Private S3 bucket + event Lambda | Keeps uploaded notes private and starts processing on `ObjectCreated`. |
| AWS | Systems Manager Parameter Store `SecureString` | Keeps the GA4 Measurement Protocol secret out of source code and app settings. |
| Google | GA4 | Receives front-end custom events and the upload-processed event. |

The Azure-hosted browser calls the AWS API over HTTPS, so the providers exchange real application traffic. Task data is scoped to the signed-in Entra tenant and user. Only the static website assets are publicly readable; uploaded notes stay in a private S3 bucket.

## Cost guardrails

- Create a **$5 monthly budget alert** in AWS and Azure before deploying application resources. Alerts notify; they do not stop charges.
- Prefer serverless and on-demand services. The app stores small notes only, limits each upload to 2 MiB, and has no NAT gateway, VM, or Kubernetes cluster.
- The expected usage is a short, low-volume class demo. Actual cost is not yet measured; add dated AWS and Azure Cost Management screenshots here after deployment. Keep the combined project below **$30 USD** and destroy the demo stack after recording.
- Free tiers and student credits depend on account eligibility and can change. Do not treat them as a guarantee of zero cost.

## Development and checks

The web config contains safe placeholders until Terraform outputs are available. Sign-in and API calls require a deployed Entra registration and API URL.

```sh
cd app/web
npm ci
npm run check
npm run build
```

Run the backend unit tests from the repository root:

```sh
PYTHONPATH=app/api python3 -m unittest discover -s app/api/tests -v
PYTHONPATH=app/processor python3 -m unittest discover -s app/processor/tests -v
```

Latest local checks (2026-12-03): all 9 Python unit tests pass; `npm run check` and `npm run build` pass. These checks cover local code only; cloud sign-in, S3 events, and GA4 still need an end-to-end deployment test.

## Deployment

Deployment instructions will be completed after the Terraform remote-state bootstrap, AWS and Azure OIDC roles, and GitHub Actions workflows are implemented and tested. The intended path is: budget alerts → Terraform bootstrap → Terraform plan on pull request → OIDC deployment after merge to `main` → smoke test → demo recording → `terraform destroy`.

## Deliverables still to add

- Terraform for all AWS and Azure resources, including the remote state backend.
- GitHub Actions checks/plan on pull requests and OIDC deployment on merge to `main`.
- Exact low-volume cost estimate and screenshots of actual AWS and Azure cost.
- Demo video link (10 minutes maximum).
- Confirmed contribution list for all team members.

## Contributions

| Member | Contribution |
|---|---|
| Hilal | Project direction, cloud architecture, and initial application implementation. |
| Team members | Add names and verified contributions before final submission. |

## Exam preparation

The bilingual, concise oral-exam Q&A for each project part is maintained in [PLAN.md](PLAN.md) and will be expanded as each part is implemented.
