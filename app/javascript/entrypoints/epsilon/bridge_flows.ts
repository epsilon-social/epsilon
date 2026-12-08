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

// Hovering a legend line previews its ribbon above (and hovering a ribbon
// lights up its legend line), so the sentence and the cable read as one
// thing without changing any state. Elements are server-rendered once, so
// bind directly — mouseenter/leave don't bubble, which keeps delegation
// from flickering as the pointer crosses child nodes.
const peek = (flowId: string, active: boolean) => {
  document
    .querySelector(`.bridge-flows__group[data-flow="${flowId}"]`)
    ?.classList.toggle('bridge-flows__group--peek', active);
  document
    .querySelector(`.bridge-flows__legend-item[data-flow="${flowId}"]`)
    ?.classList.toggle('bridge-flows__legend-item--peek', active);
};

const bindPeek = (selector: string) => {
  document.querySelectorAll<HTMLElement>(selector).forEach((el) => {
    const flowId = el.dataset.flow;
    if (!flowId) return;
    el.addEventListener('mouseenter', () => {
      peek(flowId, true);
    });
    el.addEventListener('mouseleave', () => {
      peek(flowId, false);
    });
  });
};

bindPeek('.bridge-flows__legend-item');
bindPeek('.bridge-flows__group');
