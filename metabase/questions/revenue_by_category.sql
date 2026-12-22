select
    p.category,
    sum(i.net_revenue) as net_revenue
from marts.fct_order_items as i
inner join marts.dim_products as p on i.product_id = p.product_id
where true
    [[and format_date('%Y', order_date) = {{year}}]]
    [[and format_date('%B', order_date) = {{month}}]]
group by p.category
order by net_revenue desc
limit 10
