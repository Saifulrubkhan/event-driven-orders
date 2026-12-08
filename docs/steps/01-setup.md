# Step 1: project setup and budget alert

**Goal:** have your tools ready, your AWS account connected, a $20 budget alert live, and the project on GitHub.

**Time:** about 1 hour. **Cost:** $0.

## 1. Install the tools

Open PowerShell and run:

```powershell
winget install Hashicorp.Terraform
winget install Amazon.AWSCLI
winget install Git.Git
winget install Python.Python.3.13
```

Close PowerShell, open a new window, and check that each one works:

```powershell
terraform -version
aws --version
git --version
python --version
```

In VS Code, install the **Draw.io Integration** extension (by Henning Dieterichs) so you can open `docs/architecture.drawio` right in the editor.

## 2. Connect the AWS CLI to your account

Use a user with admin rights, **not the root user**.

If you use IAM Identity Center (recommended):

```powershell
aws configure sso
```

If you use an IAM user with access keys:

```powershell
aws configure
```

Use `ca-central-1` as the region and `json` as the output format. Then check that it works:

```powershell
aws sts get-caller-identity
```

You should see your account number and user name.

## 3. Create the budget alert with Terraform

```powershell
cd e:\devops_projects\event-driven-orders\terraform
Copy-Item terraform.tfvars.example terraform.tfvars
notepad terraform.tfvars      # put your real email in alert_email
terraform init
terraform fmt
terraform validate
terraform plan
terraform apply
```

`plan` should show **1 to add**. Type `yes` at the `apply` prompt.

**Check it worked:** in the AWS console, open Billing and Cost Management, then Budgets. You should see `event-driven-orders-monthly-limit` with a $20 limit.

## 4. Put the project on GitHub

```powershell
cd e:\devops_projects\event-driven-orders
git init -b main
git add .
git status        # make sure terraform.tfvars and .terraform are NOT listed
git commit -m "Step 1: project setup, architecture diagram, budget alert"
```

Create an empty public repo on GitHub called `event-driven-orders` (no README, no .gitignore), then:

```powershell
git remote add origin https://github.com/Saifulrubkhan/event-driven-orders.git
git push -u origin main
```

## 5. Turn the diagram into an image the README can show

A `.drawio` file is only XML, so the README and GitHub can't display it. Convert it to a `.drawio.png`, which is a normal PNG with the diagram stored inside, so it still opens for editing:

1. Open `docs/architecture.drawio` in VS Code.
2. Press `Ctrl+Shift+P` and run **Draw.io: Convert To...**
3. Choose **.drawio.png**.
4. Check that `docs/architecture.drawio.png` now exists, then commit and push it.

## What to say about this step in an interview

- "I put a budget alert in Terraform before building anything, so a mistake can never surprise me with a bill."
- "Every resource gets a Project tag from the provider's `default_tags`, so I can see what this project costs in Cost Explorer."
- "State is local for now. In step 5 I move it to S3 so the pipeline can run Terraform too."

## Done when

- [ ] All four tools print a version
- [ ] `aws sts get-caller-identity` shows your account
- [ ] The budget shows in the AWS console
- [ ] The repo is on GitHub, and `terraform.tfvars` is **not** in it
- [ ] `docs/architecture.drawio.png` shows in the README
