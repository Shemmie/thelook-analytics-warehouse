-- One row per finished month, up to the one picked in the filters. Metabase shows
-- the last row and compares it with the row before.
-- The current month is left out, because it is not complete yet.
with months as (
    select
        date_trunc(order_date, month) as month,
        sum(net_revenue) as net_revenue,
        count(*) as orders,
        round(sum(net_revenue) / nullif(countif(net_revenue > 0), 0), 2) as average_order_value,
        round(100 * countif(status in ('cancelled', 'returned')) / count(*), 1) as percent_lost
    from marts.fct_orders
    where order_date < (select date_trunc(max(order_date), month) from marts.fct_orders)
    group by month
)

select *
from months
where month <= (
    select max(month)
    from months
    where true
        [[and format_date('%Y', month) = {{year}}]]
        [[and format_date('%B', month) = {{month}}]]
)
order by month
