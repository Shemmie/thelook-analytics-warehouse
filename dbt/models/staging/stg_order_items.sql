select
    id as order_item_id,
    order_id,
    user_id,
    product_id,
    lower(status) as status,
    round(cast(sale_price as numeric), 2) as sale_price
from {{ source('raw', 'order_items') }}
