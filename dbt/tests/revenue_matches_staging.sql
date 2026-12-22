-- Recomputes net revenue straight from staging. If a join in the marts drops
-- or duplicates rows, the two totals differ and this returns a row.
with expected as (
    select sum(i.sale_price) as net_revenue
    from {{ ref('stg_order_items') }} as i
    where i.status not in ('cancelled', 'returned')
        and i.order_id not in (
            select order_id from {{ ref('stg_orders') }} where ordered_at > loaded_at
        )
),

actual as (
    select sum(net_revenue) as net_revenue
    from {{ ref('agg_daily_revenue') }}
)

select
    expected.net_revenue as expected,
    actual.net_revenue as actual
from expected
cross join actual
where expected.net_revenue is distinct from actual.net_revenue
