-- The shop records no checkout step, and most visits skip the home page and
-- start on a product, so the funnel has these three steps.
with visits as (
    select *
    from marts.fct_sessions
    where true
        [[and format_date('%Y', visit_date) = {{year}}]]
        [[and format_date('%B', visit_date) = {{month}}]]
)

select 1 as position, 'Viewed a product' as step, countif(viewed_product) as visits from visits
union all
select 2, 'Added to cart', countif(added_to_cart) from visits
union all
select 3, 'Bought', countif(purchased) from visits
order by position
