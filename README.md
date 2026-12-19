# terraform-ecs-ecr-alb
terraform-ecs-ecr-alb

# Terraform Project 4: End-To-End Terraform Automation for Container Application Deployment with Automated ECR image delivery + Secrets-backed ECS Fargate Tasks + ALB routing and CloudWatch observability

**Architectural Diagram:**

<img width="750" height="572" alt="AWS ECS TF-Copy of Page-1 drawio" src="https://github.com/user-attachments/assets/e94e673b-5517-463d-a036-1777ea348e9f" />

**Real-world problem**

**Problem summary:**

You need to run a containerized web application in production without managing EC2 hosts, with secure secrets, automated image delivery, and public access behind a load balancer.

**Challenges:** building and storing container images, providing tasks secure access to secrets, ensuring tasks can pull images and report logs, exposing the app reliably to users, and deploying repeatably across environments.

**Solution summary**

**How this project solves it?**

1. **ECR repository:** Stores and versioned container images so deployments use tagged images.

2. **Local image push (or CI integration):** Ensures the image is available in ECR before registering the task.

3. **ECS Fargate task + service:** Runs containers serverlessly (no host management) with specified CPU/memory and platform version.

4. **ALB + target group + listener:** Routes HTTP traffic to tasks, and health checks ensure only healthy tasks receive traffic.

5. **IAM execution role + Secrets Manager mapping:** Let tasks securely retrieve secrets (no plaintext creds in code).

6. **CloudWatch logs:** Centralize application logs for troubleshooting.

7. **Security groups + network config:** Ensures tasks have outbound access to AWS APIs/ECR and restricts inbound to the ALB.

8. **Terraform (IaC):** Makes this architecture reproducible, reviewable, and version controllable across dev/stage/prod.

**Step-By-Step Implementation:**

**Install Terraform:** https://developer.hashicorp.com/terraform/tutorials/aws-get-started/install-cli

**Install AWS CLI:** https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html

**Configure AWS CLI:** https://youtu.be/TF9oisb1QJQ

**Create an S3 Bucket:** _aws s3api create-bucket --bucket tf-state- --region us-east-1_ # Optional, only required if you want Terraform state file to be stored on an S3 bucket

**Optional, only required if you want Terraform state file locking enabled**
**Create DynamoDB table for state locking:** _aws dynamodb create-table --table-name tf-locks --attribute-definitions AttributeName=LockID,AttributeType=S --key-schema AttributeName=LockID,KeyType=HASH --provisioned-throughput ReadCapacityUnits=1,WriteCapacityUnits=1 --region us-east-1_

**Explanation of the different command flags:**

--table-name tf-locks → Name of the DynamoDB table

--attribute-definitions → Defines LockID as a string (S)

--key-schema → Sets LockID as the partition key (HASH)

--provisioned-throughput → 1 read & 1 write per second (enough for Terraform)

--region → Region where the table will be created

**Install git:** https://git-scm.com/downloads

**Clone the repo:** git clone https://github.com/bhavukm/terraform-ecs-ecr-alb.git

cd terraform-ecs-ecr-alb

**Note: Replace all placeholders in the Terraform script files.**

### Deployment input selection

Choose one of `dev`, `test`, `staging` or `prod` explicitly. For local training
use `-var-file=dev.tfvars -var environment=dev` with the private network inputs.
The development file binds its settings to dev without selecting an environment.

[Terraform variable precedence](https://developer.hashicorp.com/terraform/language/values/variables)
from lowest to highest is defaults, `TF_VAR_*`, `terraform.tfvars`,
`terraform.tfvars.json`, automatic `*.auto.tfvars` and `*.auto.tfvars.json` in
lexical order, then `-var` and `-var-file` in argument order. Later values win.
Keep the tracked stub comment-only. This project rejects automatic assignments.

CI must bind environment, AWS account, region, workspace and backend to a trusted
deployment target, reject conflicting inputs and inspect effective values before
approval. A later CLI assignment can override an environment variable. Staging
and production require HTTPS, deletion protection and an explicit secret decision.
Only same-account secret references are supported.

### Terraform module boundaries

The root configuration composes the `networking`, `iam`, `edge` and `ecs`
modules. The ECS module owns the cluster, task definition and service; the root
retains the ECR repository, CloudWatch log group, ACM certificate and Route 53
records, and passes their required values and readiness dependencies into the
child modules.

### Local security qualification

Use a backend-free copy with the locked providers installed. Run the mocked
Terraform tests and the Python suites in `tests/`, including
`remediation_policy.py`, `remediation_mutations.py` and `remediation_controls.py`.
These use synthetic identifiers. The static Apache container allowlist checks
structure and cannot detect every possible plaintext secret.

### Future production cutover

A dependency edge orders creation but cannot prove TLS readiness. For an existing
HTTP deployment, separately review a transitional configuration that keeps HTTP
forwarding until HTTPS is verified. Check DNS, SNI, hostname, certificate chain,
TLS negotiation, target health, the home page and a static asset externally.
Only then activate 301 and verify host, path and query preservation. Keep port 443
and a valid certificate serving during rollback because browsers may cache 301s.

**From the output, copy the ALB DNS Endpoint:**

alb_dns_name = "alb-dev-ACCOUNT-ID.us-east-1.elb.amazonaws.com"

Navigate to the browser and verify that the application is running:

**Note:** Please wait for a few minutes as ECS Task can take a few minutes to reach **Running** Status. Verify that from AWS ECS Dashboard.

<img width="1901" height="1015" alt="image" src="https://github.com/user-attachments/assets/99e32eb6-5096-48e1-b0e0-eb965f505e32" />

On the AWS Management Console: Please verify that all the resources have been created:

1. AWS ECR Repository and container images with proper tags.

2.  CloudWatch Log Group for ECS

3.  IAM Role for ECS Task Execution and IAM policies

4.  Security Group for ECS tasks

5.  ECS Cluster

6.  ALB + Target Group + Listener

7.  ECS Task + Service (Fargate)

## Terraform module ownership

The root module connects the application to its infrastructure. Start with the
following files when tracing a deployment.

| Root file | Child module | Responsibility |
| --- | --- | --- |
| network.tf | [Networking](modules/networking/) | VPC selection, subnets, routing and security groups |
| review.tf | [Review context](modules/review_context/) | Context for existing-network checks |
| iam.tf | [IAM](modules/iam/) | Task execution role and scoped permissions |
| main.tf | [ECR](modules/ecr/) | Immutable application image repository |
| main.tf | [CloudWatch](modules/cloudwatch/) | ECS log group with seven-day retention |
| main.tf | [Edge](modules/edge/) | Application Load Balancer, target group and listeners |
| main.tf | [ECS](modules/ecs/) | Cluster, task definition and private Fargate service |

The root keeps publication authorization and image digest verification in
`delivery.tf`, environment safeguards in `security.tf`, and certificate and DNS
resources in `tls.tf`. Trace service startup through the verified image,
execution permissions, networking and listener readiness inputs in `main.tf`.

Keep the 38 address mappings in `moved.tf` when upgrading existing deployments.
Before applying, review a separately authorized plan against the intended
state for unexpected replacements, deletions and changes to instance keys.
