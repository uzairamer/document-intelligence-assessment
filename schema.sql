-- RDS Tables

CREATE TABLE tbl_users (
    user_id BIGSERIAL PRIMARY KEY,
    email VARCHAR(255) UNIQUE NOT NULL,
    full_name TEXT NOT NULL,
    organization TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE tbl_documents (
    document_id BIGSERIAL PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES tbl_users(user_id),
    document_type VARCHAR(50) NOT NULL,
    s3_path TEXT NOT NULL,
    status VARCHAR(30) DEFAULT 'uploaded',
    uploaded_at TIMESTAMPTZ DEFAULT NOW(),
    processed_at TIMESTAMPTZ
);

CREATE TABLE tbl_dip_metadata (
    metadata_id BIGSERIAL PRIMARY KEY,
    document_id BIGINT NOT NULL REFERENCES tbl_documents(document_id),
    stage VARCHAR(50) NOT NULL,
    model_name TEXT,
    model_version TEXT,
    execution_time_ms INT,
    success BOOLEAN DEFAULT TRUE,
    error_message TEXT,
    confidence_score NUMERIC(5,4),
    output_s3_path TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW()
);


-- SNOWFLAKE CANONICAL MODELS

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

CREATE TABLE tbl_bank_statements (
    id BIGSERIAL PRIMARY KEY,
    user_id BIGINT NOT NULL,
    document_id BIGINT NOT NULL,
    account_holder_name TEXT NOT NULL,
    account_number VARCHAR(100) NOT NULL,
    bank_name TEXT,
    statement_start_date DATE NOT NULL,
    statement_end_date DATE NOT NULL,
    currency VARCHAR(10),
    transaction_date DATE NOT NULL,
    description TEXT,
    reference_number VARCHAR(100),
    debit_amount NUMERIC(12, 2),
    credit_amount NUMERIC(12, 2),
    balance NUMERIC(12, 2)
);

CREATE TABLE tbl_invoices (
    id BIGSERIAL PRIMARY KEY,
    user_id BIGINT NOT NULL,
    document_id BIGINT NOT NULL,
    invoice_number VARCHAR(100) NOT NULL,
    invoice_date DATE NOT NULL,
    due_date DATE,
    vendor_name TEXT NOT NULL,
    vendor_address TEXT,
    customer_name TEXT,
    customer_address TEXT,
    subtotal NUMERIC(12, 2),
    tax_amount NUMERIC(12, 2),
    total_amount NUMERIC(12, 2) NOT NULL,
    currency VARCHAR(10) DEFAULT 'USD',
    source_s3_path TEXT
);
