# Technical Overview: Basira - A Document Intelligence Platform
## Background
Basira is a Document Intelligence Platform from Aajil, a fintech platform serving SMEs. In its current state, it allows users to upload their documents (bank statements, invoices, commercial registrations, and identity records) via an API and performs OCR to extract text and convert it into JSON. In this writeup, I present a proposal to augment the capabilities of Basira to let it classify, OCR, extract, validate and summarize using AI Models while keeping it scalable, auditable and extensible.

## System Architecture
### Provide an Upload Endpoint to User at Scale
I am using Fast API to provide the user with an upload endpoint. Fast API will be hosted as a microservice with AWS Elastic Kubernetes Service. The reason for choosing EKS is to ensure scalability and reliability. The Kubernetes control plane can detect failures of the pods and will launch the pod again with the desired state. The AWS Load Balancer or Kubernetes can itself scale the number of instances of the running pods defined in the cluster config using Fargate. It will make sure that the requests of the users are always getting handled at scale.

Pods can be automatically scaled down based on request volume, according to minimum cluster size configurations.

#### Step 1: Accept the file provided by user
```python
@app.post("/upload/")
async def upload(file: UploadFile = File(...)):
...
```

#### Step 2: Upload the file to S3
The raw files uploaded by the user will be stored in S3. It's generally a good idea to keep the data partitioned by attributes by which we will be accessing the data frequently. To get the ball rolling, I will upload the files based on the current_date and user_id. The `dip/raw_files` prefix will be considered as the bronze layer in our implementation of `Medallion Architecture`. We can use boto library to upload the file to S3.

```bash
s3://aajil-basira/dip/raw_files/{current_date}/{user_id}/
```

#### Step 3: Trigger Airflow DAG / AWS Step Function to Process The Document
Upon successful completion of the file upload to S3, we can either trigger the DAG via Airflow's REST API directly.

The `s3_path` in the following payload is the fully qualified S3 path

```python

payload = {
    "dag_run_id": "document_intelligence_pipeline",
    "conf": {
        "doc_id": "112233",
        "s3_path": "s3://aajil-basira/dip/raw_files/2025-11-15/123/invoice.pdf"
    }
}

response = requests.post(
    AIRFLOW_API_URL,
    headers={
        "Content-Type": "application/json",
        "Authorization": f"Bearer {AIRFLOW_TOKEN}"
    },
    json=payload
)

print(response.status_code, response.text)
```

OR, we can publish an event into SQS that will actually fire a lambda function that will trigger the Airflow Dag.

This step can be avoided if we only need to trigger the Airflow DAG or AWS Step Function State Machine. The Airflow trigger also needs to be fast. But, if there is a requirement that some other events also need to happen or if triggering a DAG takes time, then publishing an event into SQS makes a lot of sense. Because it’s best practice to avoid overloading the /upload/ route.

```python
payload = {
      "doc_id": "112233",
      "s3_path": "s3://aajil-basira/dip/raw_files/2025-11-15/123/invoice.pdf"
  }

response = sqs.send_message(
    QueueUrl=QUEUE_ARN,
    MessageBody=json.dumps(payload)
)

return {
    "status": "Event Published",
    "message_id": response["MessageId"]
}
```

### Topic: Document Intelligence Pipeline Workflow
Each step of the pipeline comprises of its own AWS Lambda function. The rationale behind using Lambda, given it's execution time and memory limitations, is that each step should only take a few minutes. Any task that takes longer will attract an optimization. The lambda functions will be executing code from our published docker images to AWS Elastic Container Registry.

Regarding AI model selection, we have a variety of options available at hand. We can use open source models provided on a platform like hugging face for each step. The only challenge here would be retraining the weights of the models using PyTorch etc. We can also opt-in with the managed services provided by AWS, Microsoft, Google or any such provider. I am providing a list of models for each step in our pipeline.

[Classification - LayoutLMv3 by Microsoft](https://huggingface.co/microsoft/layoutlmv3-base)

[OCR - Deepseek OCR](https://huggingface.co/deepseek-ai/DeepSeek-OCR)

[OCR - AWS Textract](https://aws.amazon.com/textract/)

[Summarization - GPT OSS 2b or 20b](https://huggingface.co/openai/gpt-oss-20b)

Each of the models can be hosted on our AWS EC2 machines with good enough GPU VRAM. For instance, we can use `g5.xlarge` that has `4 cores, 16GB RAM and NVIDIA A10G 24GB VRAM`.

If EC2 isn't an option, we can use `AWS SageMaker` for this very purpose that can allow us to provide a model and let it auto load balance.

```python
from sagemaker.huggingface import HuggingFaceModel

hub_model = HuggingFaceModel(
    model_data="s3://aajil-basir/models/gpt-oss-2b.tar.gz", 
    transformers_version="4.0",
    pytorch_version="1.0",
    py_version="py39",
    env={
        "HF_MODEL_ID": "openai/gpt-oss-2b",
        "HF_TASK": "text-generation"
    },
    role="arn:..."
)

predictor = hub_model.deploy(
    instance_type="ml.g5.xlarge",
    initial_instance_count=1
)
```


### Validation
The data validation can be done by a series of steps and techniques
1. By looking at the confidence scores of the AI Models. For instance, AWS Textract provides confidence values by which we can evaluate the extracted data.
2. We can gather historical model accuracy scores of a particular model based on the document type.
3. Schema validations using a Python library like Great Expections can add to the overall value.
4. By looking at the aforementioned parameters like Model Accuracy and Confidence scores, if they are below a certain threshold, human intervention can play a crucial role to get the best of both worlds.


### Topic: Lambda Outputs and Silver Layer
Output of each lambda function can be stored in a separate S3 prefix. This allows us to traceback each step given the user_id and document_id. This can be considered as our Silver layer as the data is in a structured JSON format. Each of the prefix has an output from its respective step.

```bash
aws s3 ls s3://aajil-basira/dip/lambda_output/{current_date}/{user_id}/{document_id}/
              PRE classification/
              PRE ocr/
              PRE extraction/
              PRE validation/
              PRE summarization/
```

### Topic: Mapping Data to Canonical SQL Models
In order for us to run analytics on the extracted data, it is important to fully understand the document types that we offer. We can create a target or canonical model on which the user data gets mapped on. For instance, the identity document

```sql
CREATE TABLE tbl_identity_documents (
    id PRIMARY KEY BIGSERIAL,
    user_id BIGINT NOT NULL,
    document_id BIGINT NOT NULL,
    full_name TEXT NOT NULL,
    first_name TEXT NOT NULL,
    last_name TEXT NOT NULL,
    gender VARCHAR(10) NOT NULL,
    nationality VARCHAR(100) NOT NULL,
    date_of_birth DATE NOT NULL,
    place_of_birth TEXT,
    document_number VARCHAR(100),
    issuing_country VARCHAR(100),
    issue_date DATE,
    expiry_date DATE
);
```
We can have two types of fields in the canonical models, must have (NOT NULL) and good to have (NULLABLE).

Same goes for all the other document types.

### Topic: Role of AWS RDS
The RDS will be used to store the following
1. Users Details (tbl_users)
2. Document Details (tbl_documents)
3. Metadata for Document Intelligence Pipeline (tbl_dip_metadata)


### Topic: Role of Snowflake
In order the perform analytics, we can use a datastore that is inherently columnar based which allows us for speedy OLAP operations. The benefit of using Snowflake is that it has separate decoupled memory and compute architecture. It's modern and works very well with AWS.

### Snowflake as Silver++ Layer
We can store the output of Lambda functions directly in snowflake as external tables. This allows us to query user's intermediate structured data using SQL which can be very handy.

### Snowflake as Gold Layer & dbt
After mapping the user's data to our canonical models, we can perform transformations, aggregations and all types of SQL operation on the data. We can use Apache Superset, Metabase, Power BI to power analytics dashboards or even serve our own web application.

### Topic: Role of AWS Cloudwatch
Output of all the tasks will be published in the form of logs to AWS Cloudwatch
