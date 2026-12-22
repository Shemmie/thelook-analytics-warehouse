select
    id as product_id,
    trim(name) as product_name,
    coalesce(nullif(trim(brand), ''), 'Unknown') as brand,
    category,
    department,
    -- prices arrive as floats such as 49.990001678466797
    round(cast(cost as numeric), 2) as cost,
    round(cast(retail_price as numeric), 2) as retail_price
from {{ source('raw', 'products') }}
