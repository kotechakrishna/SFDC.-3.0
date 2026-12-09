import { LightningElement, api } from 'lwc';

/**
 * Numbered stepper: 1 --- 2 --- 3 --- 4.
 * Steps before `currentIndex` are done (green), the current one is blue, the rest grey.
 *
 * steps = [{ label }]   (label shows as the tooltip)
 * Fires `stepclick` with detail { index } when a step is clicked.
 */
export default class PgpStepper extends LightningElement {
    @api steps = [];
    @api currentIndex = 0;

    get items() {
        const current = Number(this.currentIndex) || 0;
        return (this.steps || []).map((s, i) => {
            let state = '';
            if (i < current) {
                state = ' done';
            } else if (i === current) {
                state = ' now';
            }
            return {
                key: `step-${i}`,
                index: i,
                number: i + 1,
                label: s.label,
                dotClass: `dot${state}`,
                lineClass: i < current ? 'line done' : 'line',
                showLine: i > 0,
                ariaCurrent: i === current ? 'step' : 'false'
            };
        });
    }

    handleClick(event) {
        this.dispatchEvent(new CustomEvent('stepclick', { detail: { index: Number(event.currentTarget.dataset.index) } }));
    }
}