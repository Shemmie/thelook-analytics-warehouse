with sales as (
    select
        p.category,
        p.product_name,
        sum(i.net_revenue) as net_revenue,
        sum(i.margin) as margin
    from marts.fct_order_items as i
    inner join marts.dim_products as p on i.product_id = p.product_id
    where true
        [[and format_date('%Y', order_date) = {{year}}]]
        [[and format_date('%B', order_date) = {{month}}]]
    group by p.category, p.product_name
)

select
    category,
    product_name,
    net_revenue,
    round(100 * margin / nullif(net_revenue, 0), 1) as margin_percent
from sales
qualify row_number() over (partition by category order by net_revenue desc, product_name) = 1
order by net_revenue desc
