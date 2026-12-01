// Proxies Google Places/Geocoding REST calls server-side.
//
// Google's legacy Places API (maps.googleapis.com/maps/api/place/*, /geocode/*)
// never returns Access-Control-Allow-Origin headers, so it can't be called
// directly from a browser (Flutter web). It also rejects HTTP-referrer-restricted
// keys outright. Routing through this function sidesteps both issues: the key
// lives only as a server-side secret (GOOGLE_PLACES_SERVER_KEY, unrestricted —
// safe since it's never shipped to any client) and this function sets its own
// CORS headers on the response.

const GOOGLE_BASE = 'https://maps.googleapis.com/maps/api'
const PLACES_NEW_BASE = 'https://places.googleapis.com/v1'

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
}

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, 'Content-Type': 'application/json' },
  })
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS_HEADERS })
  }

  const key = Deno.env.get('GOOGLE_PLACES_SERVER_KEY')
  if (!key) {
    return jsonResponse({ error: 'missing GOOGLE_PLACES_SERVER_KEY' }, 500)
  }

  const url = new URL(req.url)
  const action = url.searchParams.get('action')

  // Autocomplete (New) — distinct from the other legacy-API actions below:
  // POST with a JSON body, and (unlike the legacy endpoint) returns
  // distanceMeters per suggestion when an `origin` is supplied, with no
  // extra per-suggestion request needed.
  if (action === 'autocomplete') {
    const input = url.searchParams.get('input') ?? ''
    const sessiontoken = url.searchParams.get('sessiontoken') ?? ''
    const lat = url.searchParams.get('lat')
    const lng = url.searchParams.get('lng')

    const payload: Record<string, unknown> = { input, sessionToken: sessiontoken }
    if (lat && lng) {
      // Soft bias (not a hard restriction) — ranks nearby results higher
      // without hiding a correct match further away.
      payload.locationBias = {
        circle: {
          center: { latitude: Number(lat), longitude: Number(lng) },
          radius: 50000.0,
        },
      }
      payload.origin = { latitude: Number(lat), longitude: Number(lng) }
    }

    const res = await fetch(`${PLACES_NEW_BASE}/places:autocomplete`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-Goog-Api-Key': key },
      body: JSON.stringify(payload),
    })
    const body = await res.text()
    return new Response(body, {
      status: res.status,
      headers: { ...CORS_HEADERS, 'Content-Type': 'application/json' },
    })
  }

  // Lightweight coordinate lookup (New Place Details, minimal field mask) —
  // used to compute a compass bearing from the user's location to a
  // suggestion without pulling a full Place Details response.
  if (action === 'location') {
    const placeId = url.searchParams.get('place_id') ?? ''
    const res = await fetch(`${PLACES_NEW_BASE}/places/${placeId}`, {
      headers: { 'X-Goog-Api-Key': key, 'X-Goog-FieldMask': 'location' },
    })
    const body = await res.text()
    return new Response(body, {
      status: res.status,
      headers: { ...CORS_HEADERS, 'Content-Type': 'application/json' },
    })
  }

  let googleUrl: string
  switch (action) {
    case 'details': {
      const placeId = url.searchParams.get('place_id') ?? ''
      const sessiontoken = url.searchParams.get('sessiontoken') ?? ''
      const params = new URLSearchParams({
        place_id: placeId,
        fields: 'name,geometry',
        sessiontoken,
        key,
      })
      googleUrl = `${GOOGLE_BASE}/place/details/json?${params}`
      break
    }
    case 'geocode': {
      const latlng = url.searchParams.get('latlng') ?? ''
      const params = new URLSearchParams({ latlng, key })
      googleUrl = `${GOOGLE_BASE}/geocode/json?${params}`
      break
    }
    default:
      return jsonResponse({ error: 'unknown action' }, 400)
  }

  const res = await fetch(googleUrl)
  const body = await res.text()
  return new Response(body, {
    status: res.status,
    headers: { ...CORS_HEADERS, 'Content-Type': 'application/json' },
  })
})
