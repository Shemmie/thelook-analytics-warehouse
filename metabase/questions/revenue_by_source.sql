-- Where each customer came from when they signed up.
select
    initcap(u.traffic_source) as traffic_source,
    sum(o.net_revenue) as net_revenue
from marts.fct_orders as o
inner join marts.dim_users as u on o.user_id = u.user_id
where true
    [[and format_date('%Y', order_date) = {{year}}]]
    [[and format_date('%B', order_date) = {{month}}]]
group by u.traffic_source
order by net_revenue desc
