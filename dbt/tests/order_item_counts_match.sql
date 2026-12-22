-- The order says how many items it has. Compare that with the items we hold.
-- A warning, not an error: the figure comes from the source, not from us.
{{ config(severity='warn') }}

select
    o.order_id,
    o.item_count as items_on_order,
    f.item_count as items_found
from {{ ref('stg_orders') }} as o
inner join {{ ref('fct_orders') }} as f on o.order_id = f.order_id
where o.item_count != f.item_count
