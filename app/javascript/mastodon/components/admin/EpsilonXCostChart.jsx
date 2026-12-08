// Bridges cost/operations chart (admin). Hand-rolled SVG on purpose: lines,
// hover tooltip and the left-to-right draw animation need no charting
// library, and the styling stays 100% on the --eps-* tokens. One line per
// bridge: X (billed) and LinkedIn (free API — flat zero in cost mode, real
// volumes in operations mode).

import PropTypes from 'prop-types';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';

import { defineMessages, useIntl } from 'react-intl';

const messages = defineMessages({
  period7d: { id: 'epsilon.x_costs.period_7d', defaultMessage: '7 days' },
  period30d: { id: 'epsilon.x_costs.period_30d', defaultMessage: '30 days' },
  period12m: { id: 'epsilon.x_costs.period_12m', defaultMessage: '12 months' },
  periodAll: { id: 'epsilon.x_costs.period_all', defaultMessage: 'All' },
  metricCost: { id: 'epsilon.x_costs.metric_cost', defaultMessage: 'Cost ($)' },
  metricOperations: { id: 'epsilon.x_costs.metric_operations', defaultMessage: 'Operations' },
  searchPlaceholder: { id: 'epsilon.x_costs.search_placeholder', defaultMessage: 'Filter by user…' },
  empty: { id: 'epsilon.x_costs.empty', defaultMessage: 'No activity on this period.' },
  sent: { id: 'epsilon.x_costs.tooltip_sent', defaultMessage: 'Sent' },
  withLink: { id: 'epsilon.x_costs.tooltip_with_link', defaultMessage: 'with link' },
  received: { id: 'epsilon.x_costs.tooltip_received', defaultMessage: 'Imported' },
  bridgeAll: { id: 'epsilon.x_costs.bridge_all', defaultMessage: 'All bridges' },
});

const PERIODS = ['7d', '30d', '12m', 'all'];
const WIDTH = 800;
const HEIGHT = 260;
const PAD = { top: 16, right: 16, bottom: 28, left: 48 };

const SERIES = [
  {
    bridge: 'x',
    label: 'X',
    lineClass: 'epsilon-xcost-chart__line',
    dotClass: 'epsilon-xcost-chart__legend-dot--x',
    valueFor: (point, metric) => (metric === 'cost' ? point.cost : point.operations) || 0,
  },
  {
    bridge: 'linkedin',
    label: 'LinkedIn',
    lineClass: 'epsilon-xcost-chart__line epsilon-xcost-chart__line--linkedin',
    dotClass: 'epsilon-xcost-chart__legend-dot--linkedin',
    valueFor: (point, metric) => (metric === 'cost' ? 0 : point.linkedin_operations) || 0,
  },
  {
    bridge: 'youtube',
    label: 'YouTube',
    lineClass: 'epsilon-xcost-chart__line epsilon-xcost-chart__line--youtube',
    dotClass: 'epsilon-xcost-chart__legend-dot--youtube',
    valueFor: (point, metric) => (metric === 'cost' ? 0 : point.youtube_operations) || 0,
  },
];

const reducedMotion = () =>
  window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

const niceMax = (value) => {
  if (value <= 0) return 1;
  const magnitude = Math.pow(10, Math.floor(Math.log10(value)));
  const normalized = value / magnitude;
  const step = normalized <= 1 ? 1 : normalized <= 2 ? 2 : normalized <= 5 ? 5 : 10;
  return step * magnitude;
};

const EpsilonXCostChart = ({ src }) => {
  const intl = useIntl();
  const [period, setPeriod] = useState('30d');
  const [metric, setMetric] = useState('cost');
  const [bridge, setBridge] = useState('all');
  const [username, setUsername] = useState('');
  const [query, setQuery] = useState('');
  const [data, setData] = useState(null);
  const [hover, setHover] = useState(null);
  const pathRefs = useRef({});
  const svgRef = useRef(null);

  useEffect(() => {
    const controller = new AbortController();
    const params = new URLSearchParams({ period });
    if (username) params.set('username', username);

    fetch(`${src}?${params.toString()}`, { credentials: 'same-origin', signal: controller.signal })
      .then((response) => response.json())
      .then(setData)
      .catch(() => {});

    return () => controller.abort();
  }, [src, period, username]);

  // Debounced username filter.
  useEffect(() => {
    const timer = setTimeout(() => setUsername(query.trim().replace(/^@/, '')), 400);
    return () => clearTimeout(timer);
  }, [query]);

  const points = useMemo(() => (data ? data.points : []), [data]);
  const visibleSeries = useMemo(
    () => SERIES.filter((series) => bridge === 'all' || series.bridge === bridge),
    [bridge],
  );

  const maxValue = useMemo(() => {
    const all = visibleSeries.flatMap((series) => points.map((point) => series.valueFor(point, metric)));
    return niceMax(Math.max(...all, 0));
  }, [points, metric, visibleSeries]);

  const xFor = useCallback(
    (index) => {
      const innerWidth = WIDTH - PAD.left - PAD.right;
      if (points.length <= 1) return PAD.left + innerWidth / 2;
      return PAD.left + (index * innerWidth) / (points.length - 1);
    },
    [points.length],
  );

  const coordsFor = useCallback(
    (series) => {
      const innerHeight = HEIGHT - PAD.top - PAD.bottom;
      return points.map((point, index) => ({
        x: xFor(index),
        y: PAD.top + innerHeight - (series.valueFor(point, metric) / maxValue) * innerHeight,
      }));
    },
    [points, metric, maxValue, xFor],
  );

  const linePaths = useMemo(
    () =>
      visibleSeries.map((series) => ({
        series,
        d: coordsFor(series)
          .map((point, index) => `${index === 0 ? 'M' : 'L'}${point.x.toFixed(1)},${point.y.toFixed(1)}`)
          .join(' '),
      })),
    [visibleSeries, coordsFor],
  );

  // Load animation: axes settle first, then each line draws itself left to
  // right (stroke-dashoffset), skipped under reduced motion.
  useEffect(() => {
    linePaths.forEach(({ series }, position) => {
      const path = pathRefs.current[series.bridge];
      if (!path || points.length < 2) return;

      if (reducedMotion()) {
        path.style.transition = 'none';
        path.style.strokeDasharray = 'none';
        return;
      }

      const length = path.getTotalLength();
      path.style.transition = 'none';
      path.style.strokeDasharray = `${length}`;
      path.style.strokeDashoffset = `${length}`;
      path.getBoundingClientRect(); // reflow

      path.style.transition = `stroke-dashoffset 600ms ease-out ${150 + position * 120}ms`;
      path.style.strokeDashoffset = '0';
    });
  }, [linePaths, points.length]);

  const handleMove = useCallback(
    (event) => {
      if (!svgRef.current || points.length === 0) return;

      const rect = svgRef.current.getBoundingClientRect();
      const x = ((event.clientX - rect.left) / rect.width) * WIDTH;
      let nearest = 0;

      points.forEach((_, index) => {
        if (Math.abs(xFor(index) - x) < Math.abs(xFor(nearest) - x)) nearest = index;
      });

      setHover(nearest);
    },
    [points, xFor],
  );

  const formatValue = useCallback(
    (value) => (metric === 'cost' ? `$${value.toFixed(value < 10 ? 2 : 0)}` : `${value}`),
    [metric],
  );

  const gridLines = [0.25, 0.5, 0.75, 1];
  const xTickEvery = Math.max(1, Math.ceil(points.length / 6));
  const hovered = hover !== null && points[hover] ? points[hover] : null;

  return (
    <div className='epsilon-xcost-chart'>
      <div className='epsilon-xcost-chart__filters'>
        <div className='epsilon-xcost-chart__pills' role='tablist'>
          {PERIODS.map((value) => (
            <button
              key={value}
              type='button'
              className={value === period ? 'epsilon-xcost-chart__pill epsilon-xcost-chart__pill--active' : 'epsilon-xcost-chart__pill'}
              onClick={() => setPeriod(value)}
            >
              {intl.formatMessage(messages[`period${value === 'all' ? 'All' : value}`])}
            </button>
          ))}
        </div>

        <div className='epsilon-xcost-chart__pills'>
          {['cost', 'operations'].map((value) => (
            <button
              key={value}
              type='button'
              className={value === metric ? 'epsilon-xcost-chart__pill epsilon-xcost-chart__pill--active' : 'epsilon-xcost-chart__pill'}
              onClick={() => setMetric(value)}
            >
              {intl.formatMessage(value === 'cost' ? messages.metricCost : messages.metricOperations)}
            </button>
          ))}
        </div>

        <div className='epsilon-xcost-chart__pills'>
          {['all', 'x', 'linkedin', 'youtube'].map((value) => (
            <button
              key={value}
              type='button'
              className={value === bridge ? 'epsilon-xcost-chart__pill epsilon-xcost-chart__pill--active' : 'epsilon-xcost-chart__pill'}
              onClick={() => setBridge(value)}
            >
              {value === 'all' ? intl.formatMessage(messages.bridgeAll) : value === 'x' ? 'X' : value === 'linkedin' ? 'LinkedIn' : 'YouTube'}
            </button>
          ))}
        </div>

        <input
          className='epsilon-xcost-chart__search'
          type='text'
          value={query}
          placeholder={intl.formatMessage(messages.searchPlaceholder)}
          onChange={(event) => setQuery(event.target.value)}
        />
      </div>

      {points.length === 0 ? (
        <p className='epsilon-xcost-chart__empty'>{intl.formatMessage(messages.empty)}</p>
      ) : (
        <div className='epsilon-xcost-chart__canvas'>
          <svg
            ref={svgRef}
            viewBox={`0 0 ${WIDTH} ${HEIGHT}`}
            preserveAspectRatio='none'
            onMouseMove={handleMove}
            onMouseLeave={() => setHover(null)}
          >
            {gridLines.map((ratio) => {
              const y = PAD.top + (HEIGHT - PAD.top - PAD.bottom) * (1 - ratio);
              return (
                <g key={ratio} className='epsilon-xcost-chart__grid'>
                  <line x1={PAD.left} x2={WIDTH - PAD.right} y1={y} y2={y} />
                  <text x={PAD.left - 8} y={y + 4} textAnchor='end'>{formatValue(maxValue * ratio)}</text>
                </g>
              );
            })}

            {points.map((point, index) =>
              index % xTickEvery === 0 ? (
                <text key={point.date} className='epsilon-xcost-chart__xtick' x={xFor(index)} y={HEIGHT - 8} textAnchor='middle'>
                  {point.date.slice(5)}
                </text>
              ) : null,
            )}

            {linePaths.map(({ series, d }) => (
              <path
                key={series.bridge}
                ref={(node) => {
                  pathRefs.current[series.bridge] = node;
                }}
                className={series.lineClass}
                d={d}
              />
            ))}

            {hovered && (
              <g>
                <line className='epsilon-xcost-chart__cursor' x1={xFor(hover)} x2={xFor(hover)} y1={PAD.top} y2={HEIGHT - PAD.bottom} />
                {visibleSeries.map((series) => (
                  <circle
                    key={series.bridge}
                    className={`epsilon-xcost-chart__dot${series.bridge === 'x' ? '' : ` epsilon-xcost-chart__dot--${series.bridge}`}`}
                    cx={xFor(hover)}
                    cy={coordsFor(series)[hover].y}
                    r={4}
                  />
                ))}
              </g>
            )}
          </svg>

          {hovered && (
            <div className='epsilon-xcost-chart__tooltip' style={{ left: `${(xFor(hover) / WIDTH) * 100}%` }}>
              <strong>{hovered.date}</strong>
              {visibleSeries.map((series) => (
                <span key={series.bridge}>
                  {series.label} {formatValue(series.valueFor(hovered, metric))}
                </span>
              ))}
              <span>
                {intl.formatMessage(messages.sent)} {hovered.sent_plain + hovered.sent_with_link}
                {hovered.sent_with_link > 0 && ` (${hovered.sent_with_link} ${intl.formatMessage(messages.withLink)})`}
                {' · '}
                {intl.formatMessage(messages.received)} {hovered.received}
              </span>
            </div>
          )}

          <div className='epsilon-xcost-chart__legend'>
            {visibleSeries.map((series) => (
              <span key={series.bridge} className='epsilon-xcost-chart__legend-item'>
                <i className={`epsilon-xcost-chart__legend-dot ${series.dotClass}`} />
                {series.label}
              </span>
            ))}
          </div>
        </div>
      )}
    </div>
  );
};

EpsilonXCostChart.propTypes = {
  src: PropTypes.string.isRequired,
};

export default EpsilonXCostChart;
