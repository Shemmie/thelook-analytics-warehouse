select
    u.user_id,
    u.age,
    u.gender,
    u.country,
    u.city,
    u.traffic_source,
    u.signed_up_at,
    min(o.order_date) as first_order_date,
    count(o.order_id) as order_count,
    coalesce(sum(o.net_revenue), 0) as lifetime_revenue
from {{ ref('stg_users') }} as u
left join {{ ref('fct_orders') }} as o on u.user_id = o.user_id
group by 1, 2, 3, 4, 5, 6, 7
