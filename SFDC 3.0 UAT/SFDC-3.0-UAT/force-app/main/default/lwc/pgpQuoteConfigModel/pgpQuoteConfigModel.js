/**
 * In-memory state behind the Configure Quote screens.
 *
 * - `lineDrafts` / `quoteDraft` hold edits to fields that exist in the org; they are saved.
 * - `locals` holds values typed into rows whose field is not created yet; they are kept
 *   for the session only (rendered with the pending style) and never sent to Apex.
 *
 * A row is editable only when c/pgpQuoteFieldAccess lists its field as editable, the
 * user has update access, the quote status allows edits, and the row is a direct
 * Quote / QuoteLineItem field. Everything else renders greyed out.
 *
 * The Product-Based screen shows every QuoteLineItem as its own column (`lines`).
 * The MOQ screen groups them (`products`):
 * MOQ tiers follow the org model: all QuoteLineItems of one product are its tiers.
 * The product's representative line is the Is_Primary__c line, else the lowest
 * quantity - the same rule QuoteLineItemSummation and OpportunityToOrderHandler use.
 */
import { EDITABLE_STATUSES, MOQ_GRID_ROWS, PRICING_OBJECT, ROW_INDEX } from 'c/pgpQuoteConfigSchema';
import { isConfiguredEditable } from 'c/pgpQuoteFieldAccess';
import { formatValue, getPath, isBlank, toNumber, showCurrencySymbol } from 'c/pgpUtils';

export const QUOTE = 'Quote';
export const LINE = 'QuoteLineItem';
export const PRICING = PRICING_OBJECT;
const QUOTE_LOCAL_KEY = '__quote__';

/** Control used when a row is editable and does not name one. */
function inputFor(row) {
    if (row.input) {
        return row.input;
    }
    if (row.format === 'currency' || row.format === 'number') {
        return 'number';
    }
    return row.format === 'date' ? 'date' : 'text';
}

/** MOQ-screen rows saved on every MOQ record (row key -> Quote_Line_Pricing__c field). */
const MOQ_SHARED = { decorationType: 'Decoration_Type__c', otherDeco1: 'Other_Decoration_1__c', otherDeco2: 'Other_Decoration_2__c' };

export default class QuoteConfigModel {
    constructor(data, locale, picklists = {}, locals = {}, pricing = {}) {
        this.quote = data.quote || {};
        this.lines = data.lines || [];
        this.missing = {
            [QUOTE]: new Set(data.missingQuoteFields || []),
            [LINE]: new Set(data.missingLineFields || []),
            [PRICING]: new Set(pricing.missingFields || [])
        };
        this.orgEditable = {
            [QUOTE]: new Set(data.editableQuoteFields || []),
            [LINE]: new Set(data.editableLineFields || []),
            [PRICING]: new Set(pricing.editableFields || [])
        };
        // Quote Line Pricing (child object): Is_MOQ__c = false record per line + Is_MOQ__c = true per MOQ column
        this.pricingAvailable = !!pricing.available;
        this.pricingRecords = pricing.records || [];
        this.pricingDrafts = {}; // lineId -> { field: value } for the line's Is_MOQ__c = false record
        this.moqDirty = new Set(); // lines whose MOQ grid changed
        this.locale = locale;
        this.picklists = picklists; // { Quote: { field: [{value,label}] }, QuoteLineItem: {...} }
        this.lineDrafts = {};
        this.quoteDraft = {};
        this.locals = locals;
        // UFRS-25/33/48: pallet/pack options per product (from Unit of Measure), keyed by Product Id.
        this.packing = data.packing || {};
        this._products = null;
        // MOQ rules from ConfigureQuoteController (MOQ_STEP, MAX_MOQ_TIERS).
        this.moqStep = data.moqStep || 1000;
        this.maxMoqTiers = data.maxMoqTiers || 5;
    }

    // ------------------------------------------------------------- status & access

    get currencyCode() {
        return this.quote.CurrencyIsoCode || 'INR';
    }

    get status() {
        return this.quote.Status;
    }

    get isLocked() {
        return !!this.status && !EDITABLE_STATUSES.includes(this.status);
    }

    get isDirty() {
        return Object.keys(this.lineDrafts).length > 0 || Object.keys(this.quoteDraft).length > 0
            || Object.keys(this.pricingDrafts).length > 0 || this.moqDirty.size > 0;
    }

    static objectOf(row) {
        if (row.scope === 'quote') {
            return QUOTE;
        }
        return row.scope === 'pricing' || row.scope === 'moq' ? PRICING : LINE;
    }

    isAvailable(object, path) {
        return !!path && !this.missing[object].has(path);
    }

    rowAvailable(row) {
        return this.isAvailable(QuoteConfigModel.objectOf(row), row.path);
    }

    /** Field-level decision: access lists + status lock + field-level security. */
    canEdit(object, field) {
        if (this.isLocked || !isConfiguredEditable(object, field)) {
            return false;
        }
        // Not created yet: allow typing (session only) so the layout can be reviewed.
        return this.isAvailable(object, field) ? this.orgEditable[object].has(field) : true;
    }

    /** False when the row's `requires` rule is not met on this line (e.g. Decoration Type is --None--). */
    isRowActive(row, line) {
        const rule = row.requires;
        if (!rule) {
            return true;
        }
        const ruleRow = row.scope === 'moq' ? this.moqRow(ROW_INDEX[rule.key]) : ROW_INDEX[rule.key];
        const v = this.value(ruleRow, line);
        if (rule.notIn) {
            return !isBlank(v) && !rule.notIn.includes(v);
        }
        return v === rule.value;
    }

    isRowEditable(row, line) {
        if (row.scope === 'moq' && !(row.key in MOQ_SHARED)) {
            return false; // decoration prices on the MOQ screen are entered per MOQ column only
        }
        return (row.scope === 'line' || row.scope === 'quote' || row.scope === 'pricing' || row.scope === 'moq')
            && this.isRowActive(row, line)
            && this.canEdit(QuoteConfigModel.objectOf(row), row.path);
    }

    // ------------------------------------------------------------- products & tiers

    /** Products with their tiers; cached until a line value changes. */
    get products() {
        if (!this._products) {
            const byProduct = new Map();
            this.lines.forEach((line) => {
                if (!byProduct.has(line.Product2Id)) {
                    byProduct.set(line.Product2Id, []);
                }
                byProduct.get(line.Product2Id).push(line);
            });
            this._products = [...byProduct.entries()].map(([productId, tiers]) => {
                const sorted = [...tiers].sort((a, b) => (this.lineNumber(a, 'Quantity') || 0) - (this.lineNumber(b, 'Quantity') || 0));
                const primary = sorted.find((l) => this.lineValue(l, 'Is_Primary__c') === true);
                return {
                    productId,
                    name: getPath(sorted[0], 'Product2.Name') || 'Product',
                    tiers: sorted,
                    rep: primary || sorted[0],
                    hasPrimary: !!primary,
                    // Inactive price book entry: Salesforce will not accept new lines (MOQ tiers).
                    priceInactive: getPath(sorted[0], 'PricebookEntry.IsActive') === false
                };
            });
        }
        return this._products;
    }

    productOf(productId) {
        return this.products.find((p) => p.productId === productId);
    }

    // ------------------------------------------------------------- values

    /** Current value of an org field on a line (draft first). */
    lineValue(line, field) {
        const draft = this.lineDrafts[line.Id];
        return draft && field in draft ? draft[field] : getPath(line, field);
    }

    lineNumber(line, field) {
        return toNumber(this.lineValue(line, field));
    }

    quoteValue(field) {
        return field in this.quoteDraft ? this.quoteDraft[field] : getPath(this.quote, field);
    }

    localsFor(line) {
        return this.locals[line ? line.Id : QUOTE_LOCAL_KEY] || {};
    }

    /**
     * UFRS-25/33/48: on load, default the pallet & Qty per pallet from the product's Unit of Measure.
     * Fills only blank fields (never overwrites a saved value); writes into the draft so Save persists it.
     * One pallet row auto-selects; several use the saved pallet (blank until the rep picks). Editable
     * statuses only (the isRowEditable guard enforces Draft / Costing Pricing Rejected + FLS).
     */
    applyPackingDefaults() {
        const palletRow = ROW_INDEX.palletUom;
        const qtyRow = ROW_INDEX.qtyPerPallet;
        if (!palletRow || !qtyRow) {
            return;
        }
        this.lines.forEach((line) => {
            const pk = this.packingFor(line);
            if (!pk || !pk.pallets || !pk.pallets.length || !this.isRowEditable(palletRow, line)) {
                return;
            }
            const current = this.value(palletRow, line);
            if (isBlank(current)) {
                if (pk.pallets.length === 1) {
                    this.setRowValue(palletRow, line, pk.pallets[0].code); // also sets Qty per pallet
                }
            } else {
                const pal = pk.pallets.find((p) => p.code === current);
                if (pal && pal.pieces != null && isBlank(this.value(qtyRow, line))) {
                    this.setRowValue(qtyRow, line, pal.pieces);
                }
            }
        });
    }

    /** The product's pallet/pack packing (from Unit of Measure), or null. */
    packingFor(line) {
        const pid = line && line.Product2Id;
        return (pid && this.packing && this.packing[pid]) || null;
    }

    /** The pallet row matching the line's selected Pallet_UOM__c, or null. */
    selectedPallet(line) {
        const pk = this.packingFor(line);
        if (!pk || !pk.pallets) {
            return null;
        }
        const code = this.value(ROW_INDEX.palletUom, line);
        return pk.pallets.find((p) => p.code === code) || null;
    }

    /** Raw value of a row (line may be null for quote rows). */
    value(row, line) {
        if (row.scope === 'calc') {
            const n = row.calc((key) => this.effectiveNumber(ROW_INDEX[key], line) || 0);
            // Containers per year: one figure for the whole opportunity, so only for a single-product quote.
            if (row.key === 'containersYear' && (this.products.length > 1 || !n)) {
                return '—';
            }
            return n;
        }
        // Pallet height / weight are read-only text from the selected pallet UOM row (value + unit).
        if (row.scope === 'packing') {
            const pal = this.selectedPallet(line);
            if (!pal) {
                return null;
            }
            if (row.key === 'palletWeight') {
                return pal.weight != null ? `${pal.weight} ${pal.weightUnit || ''}`.trim() : null;
            }
            return pal.height != null ? `${pal.height} ${pal.heightUnit || ''}`.trim() : null;
        }
        if (row.scope === 'moq') {
            // MOQ screen: Decoration Type / Other Decoration live on the MOQ records (Is_MOQ__c = true) only
            const shared = (this.moqGrid(line).shared || {})[row.key];
            return isBlank(shared) ? row.defaultValue : shared;
        }
        const isQuote = row.scope === 'quote';
        const object = QuoteConfigModel.objectOf(row);
        let v;
        if (this.isAvailable(object, row.path)) {
            if (isQuote) {
                v = this.quoteValue(row.path);
            } else {
                v = object === PRICING ? this.pricingValue(line, row.path) : this.lineValue(line, row.path);
            }
        } else {
            const local = this.localsFor(isQuote ? null : line);
            v = row.key in local ? local[row.key] : undefined;
        }
        if (isBlank(v) && row.fallbackPath && this.isAvailable(object, row.fallbackPath)) {
            v = isQuote ? getPath(this.quote, row.fallbackPath) : getPath(line, row.fallbackPath);
        }
        return v === undefined ? row.defaultValue : v;
    }

    /** SAP referential value used as the hint when the quoted value is empty. */
    seed(row, line) {
        return row.seedPath && line && this.isAvailable(LINE, row.seedPath) ? getPath(line, row.seedPath) : undefined;
    }

    /** Numeric value used by formulas: the entered value, else the SAP hint. */
    effectiveNumber(row, line) {
        if (!row || !this.isRowActive(row, line)) {
            return 0;
        }
        const v = toNumber(this.value(row, line));
        return v === null ? toNumber(this.seed(row, line)) : v;
    }

    // ------------------------------------------------------------- edits

    /**
     * Writes a row value. Quote rows go to the quote. Shared line rows go to every tier of
     * the product unless shareTiers is false (Product-Based screen edits one line only).
     */
    setRowValue(row, line, raw, { shareTiers = true } = {}) {
        if (!this.isRowEditable(row, line)) {
            return;
        }
        const value = inputFor(row) === 'number' ? toNumber(raw) : raw;
        if (row.scope === 'quote') {
            if (this.rowAvailable(row)) {
                this.setDraft(this.quoteDraft, getPath(this.quote, row.path), row.path, value);
            } else {
                this.setLocal(null, row.key, value);
            }
            return;
        }
        if (row.scope === 'moq') {
            const grid = JSON.parse(JSON.stringify(this.moqGrid(line)));
            grid.shared = { ...(grid.shared || {}), [row.key]: value };
            this.setMoqGrid(line, grid);
            return;
        }
        if (row.scope === 'pricing') {
            if (this.rowAvailable(row)) {
                this.setPricingField(line, row.path, value);
            } else {
                this.setLocal(line, row.key, value);
            }
            return;
        }
        const targets = row.shared && shareTiers ? this.lines.filter((l) => l.Product2Id === line.Product2Id) : [line];
        targets.forEach((target) => {
            if (this.rowAvailable(row)) {
                this.setLineField(target, row.path, value);
            } else {
                this.setLocal(target, row.key, value);
            }
        });
        // Changing the pallet replaces Qty per pallet with the new pallet's pieces (null clears it).
        // Pallet height follows automatically (it is read from the selected pallet UOM row).
        if (row.key === 'palletUom') {
            const pk = this.packingFor(line);
            const pal = pk && pk.pallets ? pk.pallets.find((p) => p.code === value) : null;
            const pieces = pal && pal.pieces != null ? pal.pieces : null;
            this.setRowValue(ROW_INDEX.qtyPerPallet, line, pieces, { shareTiers });
        }
    }

    /** Quote field set by the screen itself (e.g. Pricing Method); bypasses the access lists, not field-level security. */
    setQuoteFieldBySystem(field, value) {
        if (this.isLocked || !this.isAvailable(QUOTE, field) || !this.orgEditable[QUOTE].has(field)) {
            return false;
        }
        this.setDraft(this.quoteDraft, getPath(this.quote, field), field, value);
        return true;
    }

    /** Writes a QuoteLineItem field directly (Is_Primary__c, SAP popup). False if not allowed / not created. */
    setLineField(line, field, value) {
        if (!this.canEdit(LINE, field) || !this.isAvailable(LINE, field)) {
            return false;
        }
        const draft = { ...(this.lineDrafts[line.Id] || {}) };
        this.setDraft(draft, getPath(line, field), field, value);
        if (Object.keys(draft).length) {
            this.lineDrafts[line.Id] = draft;
        } else {
            delete this.lineDrafts[line.Id];
        }
        this._products = null;
        return true;
    }

    /** Same, falling back to a session-only value when the field is not created yet. */
    setLineFieldOrLocal(line, field, value, localKey) {
        if (!this.setLineField(line, field, value) && this.canEdit(LINE, field)) {
            this.setLocal(line, localKey, value);
        }
    }

    setDraft(draft, original, field, value) {
        if (original === value || (original === undefined && isBlank(value))) {
            delete draft[field];
        } else {
            draft[field] = value;
        }
    }

    setLocal(line, key, value) {
        const id = line ? line.Id : QUOTE_LOCAL_KEY;
        this.locals[id] = { ...(this.locals[id] || {}), [key]: value };
    }

    selectTier(product, lineId) {
        product.tiers.forEach((tier) => this.setLineField(tier, 'Is_Primary__c', tier.Id === lineId));
    }

    /** Arguments for ConfigureQuoteController.saveConfiguration. */
    get savePayload() {
        const quoteChanges = Object.keys(this.quoteDraft).length ? { Id: this.quote.Id, ...this.quoteDraft } : null;
        const lines = Object.entries(this.lineDrafts).map(([Id, fields]) => ({ Id, ...fields }));
        return { quoteChanges, lines };
    }

    clearDrafts() {
        this.lineDrafts = {};
        this.quoteDraft = {};
        if (this.pricingAvailable) {
            // saved grids are re-read from the pricing records after the reload
            this.moqDirty.forEach((lineId) => {
                const local = { ...(this.locals[lineId] || {}) };
                delete local.__moqGrid;
                this.locals[lineId] = local;
            });
        }
        this.pricingDrafts = {};
        this.moqDirty = new Set();
        this._products = null;
    }

    /** Carries unsaved edits over to a freshly loaded model. */
    adoptDrafts(previous) {
        const ids = new Set(this.lines.map((l) => l.Id));
        Object.entries(previous.lineDrafts).forEach(([id, fields]) => {
            if (ids.has(id)) {
                this.lineDrafts[id] = fields;
            }
        });
        this.quoteDraft = { ...previous.quoteDraft };
        Object.entries(previous.pricingDrafts || {}).forEach(([id, fields]) => {
            if (ids.has(id)) {
                this.pricingDrafts[id] = fields;
            }
        });
        (previous.moqDirty || new Set()).forEach((id) => {
            if (ids.has(id)) {
                this.moqDirty.add(id);
            }
        });
        this._products = null;
    }

    // ------------------------------------------------------------- Quote Line Pricing (child object)

    /**
     * The MOQ-screen version of a pricing row. The record type follows the screen that creates it:
     * Product-Based screen -> the line's Is_MOQ__c = false record; MOQ screen -> Is_MOQ__c = true records only.
     * So on the MOQ screen, Decoration Type / Other Decoration are kept with the MOQ grid (saved on every MOQ
     * record) and decoration prices have no Standard value - they are entered per MOQ column.
     */
    moqRow(row) {
        if (!row || row.scope !== 'pricing') {
            return row;
        }
        this._moqRows = this._moqRows || {};
        if (!this._moqRows[row.key]) {
            this._moqRows[row.key] = { ...row, scope: 'moq' };
        }
        return this._moqRows[row.key];
    }

    /** The line's Is_MOQ__c = false pricing record (decoration fields of the Product-Based screen). */
    stdPricingRecord(line) {
        return this.pricingRecords.find((r) => r.Quote_Line_Item__c === line.Id && !r.Is_MOQ__c);
    }

    /** The line's MOQ records (Is_MOQ__c = true) in MOQ number order. */
    moqPricingRecords(line) {
        return this.pricingRecords
            .filter((r) => r.Quote_Line_Item__c === line.Id && r.Is_MOQ__c)
            .sort((a, b) => (toNumber(a.MOQ_Number__c) || 0) - (toNumber(b.MOQ_Number__c) || 0));
    }

    pricingValue(line, field) {
        const draft = this.pricingDrafts[line.Id];
        if (draft && field in draft) {
            return draft[field];
        }
        const rec = this.stdPricingRecord(line);
        return rec ? getPath(rec, field) : undefined;
    }

    setPricingField(line, field, value) {
        if (!this.canEdit(PRICING, field) || !this.isAvailable(PRICING, field)) {
            return;
        }
        const rec = this.stdPricingRecord(line);
        const draft = { ...(this.pricingDrafts[line.Id] || {}) };
        this.setDraft(draft, rec ? getPath(rec, field) : undefined, field, value);
        if (Object.keys(draft).length) {
            this.pricingDrafts[line.Id] = draft;
        } else {
            delete this.pricingDrafts[line.Id];
        }
    }

    /** Keeps only fields this user can write (field-level security) - Apex also skips unknown fields. */
    writable(fields) {
        const out = {};
        Object.entries(fields).forEach(([k, v]) => {
            if (k === 'Id' || this.orgEditable[PRICING].has(k)) {
                out[k] = v;
            }
        });
        return out;
    }

    /**
     * Changes for ConfigureQuoteController.saveConfigurationWithPricing (null when nothing to save):
     * { upserts: [record fields], deletes: [Id] }. `cellValue(line, grid, key, index)` gives an MOQ cell value.
     */
    pricingPayload(cellValue) {
        if (!this.pricingAvailable) {
            return null;
        }
        const upserts = [];
        const deletes = [];
        const lineById = new Map(this.lines.map((l) => [l.Id, l]));
        Object.entries(this.pricingDrafts).forEach(([lineId, fields]) => {
            const rec = this.stdPricingRecord(lineById.get(lineId));
            upserts.push(this.writable({
                ...(rec ? { Id: rec.Id } : { Quote_Line_Item__c: lineId, Is_MOQ__c: false }),
                ...fields
            }));
        });
        this.moqDirty.forEach((lineId) => {
            const line = lineById.get(lineId);
            if (!line) {
                return;
            }
            const grid = this.moqGrid(line, {});
            const existing = this.moqPricingRecords(line);
            const kept = new Set();
            // shared MOQ values come from the MOQ grid - never from the Product-Based (Is_MOQ__c = false) record
            const shared = {
                Decoration_Type__c: this.value(this.moqRow(ROW_INDEX.decorationType), line) || null,
                Other_Decoration_1__c: this.value(this.moqRow(ROW_INDEX.otherDeco1), line) || null,
                Other_Decoration_2__c: this.value(this.moqRow(ROW_INDEX.otherDeco2), line) || null
            };
            grid.moqs.forEach((moq, i) => {
                if (toNumber(moq.qty) === null) {
                    return; // blank column: no record (an existing one is deleted below)
                }
                const rec = moq.id && existing.find((r) => r.Id === moq.id);
                if (rec) {
                    kept.add(rec.Id);
                }
                const fields = {
                    ...(rec ? { Id: rec.Id } : { Quote_Line_Item__c: lineId, Is_MOQ__c: true }),
                    MOQ_Number__c: i + 1,
                    MOQ_Quantity__c: toNumber(moq.qty),
                    MOQ_For_Glass__c: toNumber(moq.glassQty !== undefined && moq.glassQty !== null ? moq.glassQty : moq.qty),
                    Increase_Percent__c: toNumber(moq.inc) || 0,
                    Is_Selected__c: grid.selected === i,
                    ...shared
                };
                MOQ_GRID_ROWS.filter((g) => g.field).forEach((g) => {
                    fields[g.field] = cellValue(line, grid, g.key, i);
                });
                upserts.push(this.writable(fields));
            });
            existing.filter((r) => !kept.has(r.Id)).forEach((r) => deletes.push(r.Id));
        });
        return upserts.length || deletes.length ? { upserts, deletes } : null;
    }

    // ------------------------------------------------------------- display

    format(value, format) {
        return formatValue(value, format, { locale: this.locale, currency: this.currencyCode });
    }

    /** Symbol of the quote currency (e.g. ₹ for INR), for the price input boxes. Hidden when the
        Show Currency Symbol flag (Quote_Display_Setting__mdt) is off. */
    get currencySymbol() {
        if (!showCurrencySymbol()) {
            return '';
        }
        try {
            const part = new Intl.NumberFormat(this.locale, { style: 'currency', currency: this.currencyCode })
                .formatToParts(0).find((x) => x.type === 'currency');
            return part ? part.value : this.currencyCode;
        } catch (e) {
            return this.currencyCode;
        }
    }

    options(row, line) {
        // Pallet dropdown lists only this product's pallet UOM rows (code + label from Unit of Measure).
        if (row.key === 'palletUom') {
            const pk = this.packingFor(line);
            return pk && pk.pallets ? pk.pallets.map((p) => ({ value: p.code, label: p.label })) : [];
        }
        const object = QuoteConfigModel.objectOf(row);
        const org = this.rowAvailable(row) && this.picklists[object] ? this.picklists[object][row.path] : null;
        return org || row.options || [];
    }

    /** Cell object for c/pgpFieldInput. */
    cell(row, line, key) {
        const value = this.value(row, line);
        const seed = this.seed(row, line);
        const isNumeric = row.format === 'currency' || row.format === 'number';
        const active = this.isRowActive(row, line);
        return {
            key,
            label: row.label,
            value,
            display: this.format(value, row.format),
            readOnly: !this.isRowEditable(row, line),
            lockedReason: active ? undefined : `Enabled when ${row.requires.label}`,
            inputType: inputFor(row),
            options: this.options(row, line),
            placeholder: isBlank(seed) ? row.placeholder : `SAP: ${this.format(seed, row.format)}`,
            pending: row.scope !== 'calc' && !!row.path && !this.rowAvailable(row),
            emphasis: row.emphasis,
            // currency symbol shown inside editable price boxes (21-Oct-2026)
            currencySymbol: row.format === 'currency' ? this.currencySymbol : undefined,
            align: undefined // values start at the left (inputs and read-only cells)
        };
    }

    /** Field-grid entries for a set of rows on one line (line is ignored for quote rows; header = Quote card). */
    gridFields(rowKeys, line, { header = false } = {}) {
        return rowKeys.map((key) => {
            const row = ROW_INDEX[key];
            const label = header && row.headerLabel ? row.headerLabel : row.label;
            const source = header ? 'QUOTE' : row.source;
            return { key, label, source, help: row.help, hint: row.hint, cell: { ...this.cell(row, line, key), label } };
        });
    }

    // ------------------------------------------------------------- MOQ grid

    /**
     * MOQ grid of one line: { moqs: [{ id, qty, inc, glassQty, values: { componentKey: number } }], selected }.
     * `values` holds typed / saved cells; empty cells follow Standard x (1 + Increase %).
     * Source: the session copy, else the line's Is_MOQ__c = true pricing records, else a fresh grid.
     */
    moqGrid(line, { defaultCount = 4, step = this.moqStep } = {}) {
        const local = this.localsFor(line).__moqGrid;
        if (local) {
            return local;
        }
        // Fixed columns: MOQ 1 defaults to one step (1,000); MOQ 2..n start blank.
        const blank = (i) => ({ qty: i === 0 ? step : null, inc: 0, values: {} });
        const recs = this.pricingAvailable ? this.moqPricingRecords(line) : [];
        const moqs = [];
        for (let i = 0; i < defaultCount; i++) {
            const r = recs.find((rec) => toNumber(rec.MOQ_Number__c) === i + 1);
            if (!r) {
                moqs.push(blank(i));
                continue;
            }
            const values = {};
            MOQ_GRID_ROWS.filter((g) => g.field).forEach((g) => {
                const v = toNumber(getPath(r, g.field));
                if (v !== null) {
                    values[g.key] = v;
                }
            });
            moqs.push({
                id: r.Id,
                qty: toNumber(r.MOQ_Quantity__c),
                inc: toNumber(r.Increase_Percent__c) || 0,
                glassQty: toNumber(r.MOQ_For_Glass__c),
                values
            });
        }
        const selected = moqs.findIndex((m, i) => {
            const r = recs.find((rec) => toNumber(rec.MOQ_Number__c) === i + 1);
            return r && r.Is_Selected__c === true;
        });
        const first = recs[0];
        const shared = first
            ? Object.fromEntries(Object.entries(MOQ_SHARED).map(([key, field]) => [key, getPath(first, field)]))
            : {};
        return { moqs, selected: selected < 0 ? null : selected, shared };
    }
    /** Keeps the grid for the session; with the pricing object it is saved as MOQ records. */
    setMoqGrid(line, grid) {
        this.setLocal(line, '__moqGrid', grid);
        if (this.pricingAvailable && this.canEdit(PRICING, 'MOQ_Quantity__c')) {
            this.moqDirty.add(line.Id);
        }
    }

    /** True when MOQ values can be saved (pricing object deployed and writable). */
    get moqSavable() {
        return this.pricingAvailable && this.canEdit(PRICING, 'MOQ_Quantity__c');
    }
}