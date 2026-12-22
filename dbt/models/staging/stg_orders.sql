select
    order_id,
    user_id,
    lower(status) as status,
    num_of_item as item_count,
    cast(created_at as timestamp) as ordered_at,
    cast(shipped_at as timestamp) as shipped_at,
    cast(delivered_at as timestamp) as delivered_at,
    cast(returned_at as timestamp) as returned_at,
    _loaded_at as loaded_at
from {{ source('raw', 'orders') }}
