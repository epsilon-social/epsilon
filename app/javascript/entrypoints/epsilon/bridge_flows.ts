// Direct manipulation of the Propagations ribbons: clicking a toggleable
// ribbon submits the matching legend form — the legend stays the single
// source of truth for the PATCH, the cable is just a bigger handle on it.
import { on } from 'delegated-events';

on('click', '.bridge-flows__group--toggleable', (event) => {
  const flowId = (event.currentTarget as SVGGElement).dataset.flow;
  if (!flowId) return;

  document
    .querySelector<HTMLFormElement>(`form[data-flow-form="${flowId}"]`)
    ?.requestSubmit();
});
