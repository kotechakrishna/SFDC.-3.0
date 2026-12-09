import { LightningElement, api } from 'lwc';
import { formatValue, toNumber } from 'c/pgpUtils';

const SUGGESTION_FACTORS = [1.5, 2, 3];

/** Rounds to 2 significant digits (e.g. 437,500 -> 440,000). */
function niceNumber(n) {
    if (n <= 0) {
        return 0;
    }
    const magnitude = 10 ** (Math.floor(Math.log10(n)) - 1);
    return Math.round(n / magnitude) * magnitude;
}

/**
 * "+ Add MOQ Tier" control: opens an inline panel with a quantity input, quick-pick
 * suggestions based on the existing tiers, and validation.
 *
 * Rules (the server enforces the same - ConfigureQuoteController.addMoqTier):
 * - the quantity is a multiple of `step` (default 1,000);
 * - tiers only ascend: greater than the highest existing tier;
 * - at most `maxTiers` tiers; when reached, the control is disabled.
 *
 * existing = [numbers]   quantities already used
 * Fires `add` with detail { quantity }. The parent calls reset() once the tier is saved.
 */
export default class PgpTierAdder extends LightningElement {
    @api existing = [];
    @api disabled = false;
    @api label = 'Add MOQ Tier';
    @api locale;
    @api step = 1000;
    @api maxTiers = 5;

    isOpen = false;
    value = '';
    error = '';

    /** Closes the panel and clears the input (call after a successful add). */
    @api
    reset() {
        this.isOpen = false;
        this.value = '';
        this.error = '';
    }

    get existingSet() {
        return new Set((this.existing || []).map((q) => Number(q)));
    }

    get existingLabel() {
        const list = [...this.existingSet].sort((a, b) => a - b).map((q) => this.fmt(q));
        return list.length ? `Existing tiers: ${list.join(', ')}` : 'No tiers yet';
    }

    /** Highest existing tier (0 when there is none). */
    get highest() {
        return Math.max(0, ...this.existingSet);
    }

    get stepSize() {
        return Number(this.step) > 0 ? Number(this.step) : 1;
    }

    /** Rounds up to the next multiple of the step. */
    roundUp(n) {
        return Math.ceil(n / this.stepSize) * this.stepSize;
    }

    /** Smallest quantity the next tier may have: the next multiple of the step above the highest tier. */
    get minimum() {
        return (Math.floor(this.highest / this.stepSize) + 1) * this.stepSize;
    }

    get tierCount() {
        return (this.existing || []).length;
    }

    get isFull() {
        return this.tierCount >= Number(this.maxTiers);
    }

    get triggerDisabled() {
        return this.disabled || this.isFull;
    }

    get triggerLabel() {
        return this.isFull ? `Max ${this.maxTiers} MOQ tiers reached` : this.label;
    }

    get triggerTitle() {
        return this.isFull ? `A product can have at most ${this.maxTiers} MOQ tiers.` : undefined;
    }

    get placeholder() {
        return `${this.fmt(this.minimum)} or more`;
    }

    get ruleLabel() {
        const step = this.fmt(this.stepSize);
        const usage = `${this.tierCount} of ${this.maxTiers} tiers used.`;
        return this.highest
            ? `Multiples of ${step}, from ${this.fmt(this.minimum)} upward. ${usage}`
            : `Multiples of ${step}. ${usage}`;
    }

    get suggestions() {
        const max = this.highest;
        if (!max) {
            return [];
        }
        return [...new Set([this.minimum].concat(SUGGESTION_FACTORS.map((f) => this.roundUp(niceNumber(max * f)))))]
            .filter((q) => q > max)
            .sort((a, b) => a - b)
            .map((q) => ({ key: String(q), value: q, label: this.fmt(q) }));
    }

    get hasSuggestions() {
        return this.suggestions.length > 0;
    }

    get addDisabled() {
        return this.disabled || this.isFull || !this.value;
    }

    fmt(n) {
        return formatValue(n, 'number', { locale: this.locale });
    }

    open() {
        this.isOpen = true;
        // Focus the input once it renders.
        Promise.resolve().then(() => {
            const input = this.template.querySelector('input');
            if (input) {
                input.focus();
            }
        });
    }

    handleOpen() {
        this.open();
    }

    handleCancel() {
        this.reset();
    }

    handleInput(event) {
        this.value = event.target.value;
        this.error = '';
    }

    handleKeydown(event) {
        if (event.key === 'Enter') {
            event.preventDefault();
            this.submit();
        } else if (event.key === 'Escape') {
            this.reset();
        }
    }

    handlePick(event) {
        this.value = event.currentTarget.dataset.value;
        this.submit();
    }

    handleAdd() {
        this.submit();
    }

    submit() {
        const quantity = toNumber(this.value);
        if (this.isFull) {
            this.error = `A product can have at most ${this.maxTiers} MOQ tiers.`;
            return;
        }
        if (!quantity || quantity <= 0 || !Number.isInteger(quantity)) {
            this.error = 'Enter a whole quantity greater than zero.';
            return;
        }
        if (quantity % this.stepSize !== 0) {
            this.error = `MOQ must be a multiple of ${this.fmt(this.stepSize)} (e.g. ${this.fmt(this.minimum)}).`;
            return;
        }
        if (quantity < this.minimum) {
            this.error = this.existingSet.has(quantity)
                ? `MOQ ${this.fmt(quantity)} already exists. ${this.ruleLabel}`
                : `MOQ must be more than ${this.fmt(this.highest)} (the highest existing tier).`;
            return;
        }
        this.error = '';
        this.dispatchEvent(new CustomEvent('add', { detail: { quantity } }));
    }
}