with items as (
    select
        order_id,
        count(*) as item_count,
        sum(gross_revenue) as gross_revenue,
        sum(net_revenue) as net_revenue,
        sum(margin) as margin
    from {{ ref('fct_order_items') }}
    group by order_id
)

select
    o.order_id,
    o.user_id,
    date(o.ordered_at) as order_date,
    o.status,
    row_number() over (partition by o.user_id order by o.ordered_at, o.order_id) as customer_order_number,
    timestamp_diff(o.delivered_at, o.ordered_at, hour) as hours_to_deliver,
    i.item_count,
    i.gross_revenue,
    i.net_revenue,
    i.margin
from {{ ref('stg_orders') }} as o
inner join items as i on o.order_id = i.order_id
