-- A customer is new on their first order and returning on every later one.
-- Only the year filter applies: with one month picked, this would be a single bar.
select
    date_trunc(order_date, month) as month,
    sum(if(customer_order_number = 1, net_revenue, 0)) as new_customers,
    sum(if(customer_order_number > 1, net_revenue, 0)) as returning_customers
from marts.fct_orders
where true
    [[and format_date('%Y', order_date) = {{year}}]]
group by month
order by month
