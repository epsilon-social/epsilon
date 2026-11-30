// X bridge cost chart (admin). Hand-rolled SVG on purpose: line, hover
// tooltip and the left-to-right draw animation need no charting library,
// and the styling stays 100% on the --eps-* tokens.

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
  searchPlaceholder: { id: 'epsilon.x_costs.search_placeholder', defaultMessage: 'Filter by tester username…' },
  empty: { id: 'epsilon.x_costs.empty', defaultMessage: 'No activity on this period.' },
  sent: { id: 'epsilon.x_costs.tooltip_sent', defaultMessage: 'Sent' },
  withLink: { id: 'epsilon.x_costs.tooltip_with_link', defaultMessage: 'with link' },
  received: { id: 'epsilon.x_costs.tooltip_received', defaultMessage: 'Imported' },
});

const PERIODS = ['7d', '30d', '12m', 'all'];
const WIDTH = 800;
const HEIGHT = 260;
const PAD = { top: 16, right: 16, bottom: 28, left: 48 };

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
  const [username, setUsername] = useState('');
  const [query, setQuery] = useState('');
  const [data, setData] = useState(null);
  const [hover, setHover] = useState(null);
  const pathRef = useRef(null);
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

  // Debounced tester filter.
  useEffect(() => {
    const timer = setTimeout(() => setUsername(query.trim().replace(/^@/, '')), 400);
    return () => clearTimeout(timer);
  }, [query]);

  const points = useMemo(() => (data ? data.points : []), [data]);
  const values = useMemo(() => points.map((point) => point[metric] || 0), [points, metric]);
  const maxValue = useMemo(() => niceMax(Math.max(...values, 0)), [values]);

  const coords = useMemo(() => {
    const innerWidth = WIDTH - PAD.left - PAD.right;
    const innerHeight = HEIGHT - PAD.top - PAD.bottom;
    const step = points.length > 1 ? innerWidth / (points.length - 1) : 0;

    return values.map((value, index) => ({
      x: PAD.left + (points.length > 1 ? index * step : innerWidth / 2),
      y: PAD.top + innerHeight - (value / maxValue) * innerHeight,
    }));
  }, [points, values, maxValue]);

  const linePath = useMemo(
    () => coords.map((point, index) => `${index === 0 ? 'M' : 'L'}${point.x.toFixed(1)},${point.y.toFixed(1)}`).join(' '),
    [coords],
  );

  // The requested load animation: axes settle first, then the line draws
  // itself left to right (stroke-dashoffset), skipped under reduced motion.
  useEffect(() => {
    const path = pathRef.current;
    if (!path || coords.length < 2) return;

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

    path.style.transition = 'stroke-dashoffset 600ms ease-out 150ms';
    path.style.strokeDashoffset = '0';
  }, [linePath, coords.length]);

  const handleMove = useCallback(
    (event) => {
      if (!svgRef.current || coords.length === 0) return;

      const rect = svgRef.current.getBoundingClientRect();
      const x = ((event.clientX - rect.left) / rect.width) * WIDTH;
      let nearest = 0;

      coords.forEach((point, index) => {
        if (Math.abs(point.x - x) < Math.abs(coords[nearest].x - x)) nearest = index;
      });

      setHover(nearest);
    },
    [coords],
  );

  const formatValue = useCallback(
    (value) => (metric === 'cost' ? `$${value.toFixed(value < 10 ? 2 : 0)}` : `${value}`),
    [metric],
  );

  const gridLines = [0.25, 0.5, 0.75, 1];
  const xTickEvery = Math.max(1, Math.ceil(points.length / 6));
  const hovered = hover !== null && points[hover] ? { point: points[hover], coord: coords[hover] } : null;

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
                <text key={point.date} className='epsilon-xcost-chart__xtick' x={coords[index].x} y={HEIGHT - 8} textAnchor='middle'>
                  {point.date.slice(5)}
                </text>
              ) : null,
            )}

            <path ref={pathRef} className='epsilon-xcost-chart__line' d={linePath} />

            {hovered && (
              <g>
                <line className='epsilon-xcost-chart__cursor' x1={hovered.coord.x} x2={hovered.coord.x} y1={PAD.top} y2={HEIGHT - PAD.bottom} />
                <circle className='epsilon-xcost-chart__dot' cx={hovered.coord.x} cy={hovered.coord.y} r={4} />
              </g>
            )}
          </svg>

          {hovered && (
            <div className='epsilon-xcost-chart__tooltip' style={{ left: `${(hovered.coord.x / WIDTH) * 100}%` }}>
              <strong>{hovered.point.date}</strong>
              <span>{formatValue(hovered.point[metric] || 0)}</span>
              <span>
                {intl.formatMessage(messages.sent)} {hovered.point.sent_plain + hovered.point.sent_with_link}
                {hovered.point.sent_with_link > 0 && ` (${hovered.point.sent_with_link} ${intl.formatMessage(messages.withLink)})`}
                {' · '}
                {intl.formatMessage(messages.received)} {hovered.point.received}
              </span>
            </div>
          )}
        </div>
      )}
    </div>
  );
};

EpsilonXCostChart.propTypes = {
  src: PropTypes.string.isRequired,
};

export default EpsilonXCostChart;
