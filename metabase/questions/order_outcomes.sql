-- Only the year filter applies: with one month picked, this would be a single bar.
select
    date_trunc(order_date, month) as month,
    countif(status = 'complete') as completed,
    countif(status in ('processing', 'shipped')) as in_progress,
    countif(status in ('cancelled', 'returned')) as cancelled_or_returned
from marts.fct_orders
where true
    [[and format_date('%Y', order_date) = {{year}}]]
group by month
order by month
