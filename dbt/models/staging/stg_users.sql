-- Names, emails, addresses and coordinates stop here: nothing downstream
-- needs them.
select
    id as user_id,
    age,
    gender,
    -- the source mixes English and local names for the same country
    case country
        when 'España' then 'Spain'
        when 'Deutschland' then 'Germany'
        when 'Brasil' then 'Brazil'
        else country
    end as country,
    nullif(city, 'null') as city,
    lower(traffic_source) as traffic_source,
    cast(created_at as timestamp) as signed_up_at
from {{ source('raw', 'users') }}
