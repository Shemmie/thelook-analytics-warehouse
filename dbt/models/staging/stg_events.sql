-- IP addresses and locations stop here: nothing downstream needs them.
select
    id as event_id,
    session_id,
    user_id,
    event_type,
    lower(traffic_source) as traffic_source,
    cast(created_at as timestamp) as happened_at,
    _loaded_at as loaded_at
from {{ source('raw', 'events') }}
