-- One row for every day, including days without orders, so that charts and
-- rolling averages have no gaps.
with bounds as (
    select
        min(order_date) as first_day,
        max(order_date) as last_day
    from {{ ref('fct_orders') }}
),

days as (
    select order_date
    from bounds
    cross join unnest(generate_date_array(bounds.first_day, bounds.last_day)) as order_date
),

daily as (
    select
        order_date,
        count(*) as orders,
        count(distinct user_id) as customers,
        sum(gross_revenue) as gross_revenue,
        sum(net_revenue) as net_revenue,
        sum(margin) as margin
    from {{ ref('fct_orders') }}
    group by order_date
)

select
    days.order_date,
    coalesce(daily.orders, 0) as orders,
    coalesce(daily.customers, 0) as customers,
    coalesce(daily.gross_revenue, 0) as gross_revenue,
    coalesce(daily.net_revenue, 0) as net_revenue,
    coalesce(daily.margin, 0) as margin
from days
left join daily on days.order_date = daily.order_date
