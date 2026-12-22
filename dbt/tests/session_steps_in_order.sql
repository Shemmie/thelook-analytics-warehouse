-- The funnel only makes sense if nobody buys without a cart, or fills a cart
-- without looking at a product. A warning, because the events are not ours.
{{ config(severity='warn') }}

select *
from {{ ref('fct_sessions') }}
where (purchased and not added_to_cart)
    or (added_to_cart and not viewed_product)
