-- One row per visit to the shop, with how far the visitor got.
select
    session_id,
    max(user_id) as user_id, -- empty when the visitor never signed in
    max(traffic_source) as traffic_source,
    min(date(happened_at)) as visit_date,
    logical_or(event_type = 'product') as viewed_product,
    logical_or(event_type = 'cart') as added_to_cart,
    logical_or(event_type = 'purchase') as purchased
from {{ ref('stg_events') }}
where happened_at <= loaded_at
group by session_id
