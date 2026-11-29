import { useEffect, useState } from 'react';
import {
  icon,
  type LatLng,
  type LatLngTuple,
  type LeafletMouseEvent,
  type Map as LeafletMap,
  type Marker as LeafletMarker,
} from 'leaflet';
import 'leaflet/dist/leaflet.css';
import markerIconRetinaUrl from 'leaflet/dist/images/marker-icon-2x.png';
import markerIconUrl from 'leaflet/dist/images/marker-icon.png';
import markerShadowUrl from 'leaflet/dist/images/marker-shadow.png';
import { MapContainer, Marker, TileLayer } from 'react-leaflet';

/** Where the map opens when there are no coordinates yet: over the utility's sites. */
const DEFAULT_CENTER: LatLngTuple = [45.85, 15.96];

/**
 * Leaflet's own pin. Its default icon looks for these images next to its CSS,
 * which no longer works once Vite bundles it, so they are imported here.
 */
const pin = icon({
  iconUrl: markerIconUrl,
  iconRetinaUrl: markerIconRetinaUrl,
  shadowUrl: markerShadowUrl,
  iconSize: [25, 41],
  iconAnchor: [12, 41],
  shadowSize: [41, 41],
});

/** The two fields as a point on the map, or `null` (no pin) while either is blank or out of range. */
function toPosition(latitude: string, longitude: string): LatLngTuple | null {
  if (latitude.trim() === '' || longitude.trim() === '') return null;
  const lat = Number(latitude);
  const lng = Number(longitude);
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null;
  if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
  return [lat, lng];
}

/**
 * A point on the map as the two field values. `wrap()` keeps the longitude
 * within -180…180 after the map was dragged around the world; 6 decimals is
 * about 10 cm.
 */
function toFields(point: LatLng): [string, string] {
  const wrapped = point.wrap();
  return [wrapped.lat.toFixed(6), wrapped.lng.toFixed(6)];
}

/**
 * A map for picking an asset's coordinates (OpenStreetMap tiles). The form's
 * latitude and longitude fields stay the source of truth: the pin shows what
 * they hold, and a click on the map or dragging the pin writes both of them.
 */
export function LocationPicker({
  latitude,
  longitude,
  onChange,
}: {
  latitude: string;
  longitude: string;
  onChange: (latitude: string, longitude: string) => void;
}) {
  const [map, setMap] = useState<LeafletMap | null>(null);
  const position = toPosition(latitude, longitude);
  const lat = position?.[0];
  const lng = position?.[1];

  // A click on the map puts the pin there.
  useEffect(() => {
    if (map === null) return;
    const onClick = (event: LeafletMouseEvent) => onChange(...toFields(event.latlng));
    map.on('click', onClick);
    return () => {
      map.off('click', onClick);
    };
  }, [map, onChange]);

  // A value typed into the fields brings the pin into view. A point picked on
  // the map is already in view, so the map doesn't move under the cursor.
  useEffect(() => {
    if (map === null || lat === undefined || lng === undefined) return;
    if (!map.getBounds().contains([lat, lng])) {
      map.panTo([lat, lng]);
    }
  }, [map, lat, lng]);

  // `center` and `zoom` only apply when the map mounts, which the form does afresh each time it opens.
  // `isolate` keeps Leaflet's own z-indexes inside the map, so it never covers the page around it.
  return (
    <MapContainer
      ref={setMap}
      center={position ?? DEFAULT_CENTER}
      zoom={position ? 15 : 12}
      className="isolate h-56 w-full rounded-md border"
    >
      <TileLayer
        url="https://tile.openstreetmap.org/{z}/{x}/{y}.png"
        attribution='&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'
      />
      {position && (
        <Marker
          position={position}
          icon={pin}
          draggable
          eventHandlers={{
            dragend: (event) => onChange(...toFields((event.target as LeafletMarker).getLatLng())),
          }}
        />
      )}
    </MapContainer>
  );
}
