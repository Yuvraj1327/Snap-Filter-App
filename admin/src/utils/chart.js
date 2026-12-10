// Geometry helpers for the SVG charts (kept pure so they can be unit tested).

// Rounds the axis maximum up to a "nice" number so ticks are readable.
export function niceMax(value) {
  if (!(value > 0)) return 1
  const exp = 10 ** Math.floor(Math.log10(value))
  const f = value / exp
  const nice = f <= 1 ? 1 : f <= 2 ? 2 : f <= 5 ? 5 : 10
  return nice * exp
}

export function ticks(max, count = 4) {
  return Array.from({ length: count + 1 }, (_, i) => (max / count) * i)
}

// Maps values to x/y positions inside a width x height plot area.
export function linePoints(values, width, height, max) {
  const top = max > 0 ? max : 1
  const step = values.length > 1 ? width / (values.length - 1) : 0
  return values.map((v, i) => ({ x: values.length > 1 ? i * step : width / 2, y: height - (v / top) * height }))
}

export function toPath(points) {
  return points.map((p, i) => `${i === 0 ? 'M' : 'L'}${p.x.toFixed(1)},${p.y.toFixed(1)}`).join(' ')
}
