-- Revenue is defined once, here. Everything else sums these columns.
with items as (
    select
        i.order_item_id,
        i.order_id,
        i.user_id,
        i.product_id,
        date(o.ordered_at) as order_date,
        i.status,
        i.status not in ('cancelled', 'returned') as is_sale,
        i.sale_price,
        p.cost
    from {{ ref('stg_order_items') }} as i
    inner join {{ ref('stg_orders') }} as o on i.order_id = o.order_id
    inner join {{ ref('stg_products') }} as p on i.product_id = p.product_id
    -- leave out anything dated after the load that fetched it
    where o.ordered_at <= o.loaded_at
)

select
    order_item_id,
    order_id,
    user_id,
    product_id,
    order_date,
    status,
    sale_price as gross_revenue,
    if(is_sale, sale_price, 0) as net_revenue,
    if(is_sale, sale_price - cost, 0) as margin
from items
