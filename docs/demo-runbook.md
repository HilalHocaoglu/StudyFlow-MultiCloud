# StudyFlow demo runbook (maximum 10 minutes)

## Before recording

- Keep the deployed app open: [StudyFlow on Azure](https://stflow2c8e40b1.z1.web.core.windows.net).
- Open GA4 Realtime, the successful [PR plan run #32](https://github.com/HilalHocaoglu/StudyFlow-MultiCloud/actions/runs/47794100262), the successful [main deploy run #16](https://github.com/HilalHocaoglu/StudyFlow-MultiCloud/actions/runs/47794393175), and the repository README in separate tabs.
- Prepare one harmless study task and a small text note for the upload. Confirm the browser is signed in with Microsoft Entra ID.
- In GitHub Settings and AWS Systems Manager, show only the secret name and SecureString type. Never reveal or copy the secret value.
- Keep the Azure and AWS cost screenshots ready. The video must be no longer than 10 minutes.

## Recording order

| Time | Show | Explain briefly |
|---|---|---|
| 0:00–1:00 | README architecture diagram | StudyFlow's purpose; Azure hosts the static UI, AWS runs the authenticated API, database, private object storage, and event processor; the browser calls the AWS API over HTTPS. |
| 1:00–5:00 | Live app and GA4 Realtime | Sign in with Entra; create a task; refresh to show DynamoDB persistence; complete/reopen it; attach the note; show processing; point to the S3 ObjectCreated Lambda result; show `task_created` in GA4 Realtime (and `note_processed` if it arrives during the demo). |
| 5:00–9:00 | Terraform and GitHub Actions | Point out both Terraform stacks and remote state; show the PR plan run and the main deploy run; explain GitHub OIDC to AWS and Azure; show only the GitHub secret name and AWS Parameter Store SecureString metadata. |
| 9:00–10:00 | Cost evidence and next step | Show both dated cost views, explain their scopes and budget-alert limitation, name one improvement, then state that the app stack will be destroyed after recording while budget/state bootstrap is retained. |

## Final checks after recording

- Confirm duration is at most 10 minutes and playback/audio are clear.
- Upload the video to YouTube as unlisted, OneDrive, or Google Drive; copy the share link into the README.
- Run `terraform destroy` from `infra/terraform`; retain `infra/bootstrap` so remote state and budget alerts remain.
- Verify the application resources are gone in both portals and check Cost Management again.