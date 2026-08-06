from datetime import datetime

from airflow import DAG
from airflow.providers.google.cloud.transfers.gcs_to_bigquery import GCSToBigQueryOperator

PROJECT_ID = "REPLACE_AT_DEPLOYMENT"
DATASET = "food_delivery_dev"
RAW_BUCKET = "REPLACE_AT_DEPLOYMENT"

with DAG(
    dag_id="food_delivery_order_events",
    start_date=datetime(2025, 1, 1),
    schedule="*/15 * * * *",
    catchup=False,
    tags=["food-delivery", "orders"],
) as dag:
    load_orders = GCSToBigQueryOperator(
        task_id="load_orders_from_raw_json",
        bucket=RAW_BUCKET,
        source_objects=["orders/*.json"],
        destination_project_dataset_table=f"{PROJECT_ID}.{DATASET}.orders",
        source_format="NEWLINE_DELIMITED_JSON",
        write_disposition="WRITE_APPEND",
        autodetect=False,
    )
