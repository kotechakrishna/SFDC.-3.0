/**
 * lwcCustomLookup.js
 * Reusable custom lookup component with standard Salesforce look-and-feel.
 *
 * Supports:
 * - Single-select and multi-select modes
 * - Apex-backed search (pass an @AuraEnabled method reference)
 * - Static options via Map<key,value> style data
 * - Inline search with debounce
 * - Configurable icon, placeholder, label, required flag
 * - Pre-selected values
 * - Disabled/read-only state
 * - Keyboard navigation (Arrow keys, Enter, Escape)
 *
 * @api Properties:
 *   label           {String}   - Field label
 *   placeholder     {String}   - Search placeholder text
 *   iconName        {String}   - SLDS icon (e.g. 'standard:contact')
 *   required        {Boolean}  - Whether the field is required
 *   disabled        {Boolean}  - Whether the field is disabled
 *   multiSelect     {Boolean}  - Enable multi-select mode (pills)
 *   value           {String|Array} - Pre-selected record Id(s)
 *   options         {Array}    - Static options [{id, name, subtitle, icon}]
 *   searchHandler   {Function} - Async function(searchTerm) => [{id, name, subtitle, icon}]
 *   minSearchLength {Number}   - Min chars before search triggers (default 2)
 *   debounceDelay   {Number}   - Debounce delay in ms (default 300)
 *   fieldLevelHelp  {String}   - Help text shown as tooltip
 *   messageWhenInvalid {String} - Custom validation error message
 *   noResultsMessage {String}  - Shown when a search finds nothing
 *
 * Events:
 *   change - Fired when selection changes. detail: { value, record } (single) or { value, records } (multi)
 */
import { LightningElement, api, track } from 'lwc';

const ARROW_DOWN = 'ArrowDown';
const ARROW_UP = 'ArrowUp';
const ENTER_KEY = 'Enter';
const ESCAPE_KEY = 'Escape';
const DEFAULT_DEBOUNCE = 300;
const DEFAULT_MIN_SEARCH = 2;
const DEFAULT_ICON = 'standard:default';

export default class LwcCustomLookup extends LightningElement {

    // ─── Variables ───────────────────────────────────────────────
    @api label = '';
    @api placeholder = 'Search...';
    @api iconName = DEFAULT_ICON;
    @api required = false;
    @api disabled = false;
    @api multiSelect = false;
    @api minSearchLength = DEFAULT_MIN_SEARCH;
    @api debounceDelay = DEFAULT_DEBOUNCE;
    @api fieldLevelHelp = '';
    @api messageWhenInvalid = 'Complete this field.';
    @api noResultsMessage = 'No results found.';

    @track _selectedRecords = [];
    @track _searchResults = [];

    _searchTerm = '';
    _showDropdown = false;
    _isLoading = false;
    _focusedIndex = -1;
    _debounceTimer;
    _options = [];
    _searchHandler;
    _hasInteracted = false;
    _showError = false;
    _message = '';
    _hasFocus = false;

    // ─── @api Setters/Getters ────────────────────────────────────

    @api
    get value() {
        if (this.multiSelect) {
            return this._selectedRecords.map(r => r.id);
        }
        return this._selectedRecords.length > 0 ? this._selectedRecords[0].id : null;
    }
    set value(val) {
        if (val == null || val === '') {
            this._selectedRecords = [];
            return;
        }
        if (this.multiSelect && Array.isArray(val)) {
            const matched = this._options.filter(o => val.includes(o.id));
            if (matched.length > 0) {
                this._selectedRecords = [...matched];
            } else {
                this._selectedRecords = val.map(id => ({ id, name: id }));
            }
        } else if (!this.multiSelect && typeof val === 'string') {
            const matched = this._options.find(o => o.id === val);
            if (matched) {
                this._selectedRecords = [matched];
            } else {
                this._selectedRecords = [{ id: val, name: val }];
            }
        }
    }

    @api
    get options() {
        return this._options;
    }
    set options(val) {
        this._options = this._normalizeOptions(val);
        if (this._selectedRecords.length > 0 && this._options.length > 0) {
            this._selectedRecords = this._selectedRecords.map(sel => {
                const match = this._options.find(o => o.id === sel.id);
                return match || sel;
            });
        }
    }

    @api
    get searchHandler() {
        return this._searchHandler;
    }
    set searchHandler(val) {
        this._searchHandler = val;
    }

    // ─── @api Methods ────────────────────────────────────────────

    @api
    reportValidity() {
        this._hasInteracted = true;
        if (this.required && this._selectedRecords.length === 0) {
            this._showError = true;
            return false;
        }
        this._showError = false;
        return true;
    }

    @api
    checkValidity() {
        if (this.required && this._selectedRecords.length === 0) {
            return false;
        }
        return true;
    }

    @api
    clearSelection() {
        this._selectedRecords = [];
        this._searchTerm = '';
        this._searchResults = [];
        this._showDropdown = false;
        this._showError = false;
        this._fireChangeEvent();
    }

    @api
    setSelection(records) {
        const normalized = this._normalizeOptions(records);
        if (this.multiSelect) {
            this._selectedRecords = [...normalized];
        } else {
            this._selectedRecords = normalized.length > 0 ? [normalized[0]] : [];
        }
        this._searchTerm = '';
        this._showDropdown = false;
    }

    // ─── Getters ─────────────────────────────────────────────────

    get hasSelection() {
        return this._selectedRecords.length > 0;
    }

    get isSingleSelected() {
        return !this.multiSelect && this.hasSelection;
    }

    get singleSelectedName() {
        return this.hasSelection ? this._selectedRecords[0].name : '';
    }

    get singleSelectedIcon() {
        return this.hasSelection && this._selectedRecords[0].icon
            ? this._selectedRecords[0].icon
            : this.iconName;
    }

    get showInput() {
        if (this.disabled) {
            return false;
        }
        return this.multiSelect || !this.hasSelection;
    }

    get showResults() {
        return this._showDropdown && (this._searchResults.length > 0 || this._isLoading || !!this._message);
    }

    get searchResults() {
        return this._searchResults.map((item, index) => ({
            ...item,
            itemIcon: item.icon || this.iconName,
            isHighlighted: index === this._focusedIndex,
            itemClass: 'slds-media slds-listbox__option slds-listbox__option_entity slds-listbox__option_has-meta'
                + (index === this._focusedIndex ? ' slds-has-focus' : '')
        }));
    }

    get computedFormElementClass() {
        let cls = 'slds-form-element';
        if (this._showError) {
            cls += ' slds-has-error';
        }
        return cls;
    }

    get computedInputContainerClass() {
        let cls = 'slds-combobox slds-dropdown-trigger slds-dropdown-trigger_click';
        if (this._showDropdown) {
            cls += ' slds-is-open';
        }
        return cls;
    }

    get computedDropdownClass() {
        return 'slds-dropdown slds-dropdown_length-with-icon-7 slds-dropdown_fluid lwc-custom-lookup-dropdown';
    }

    get showHelpText() {
        return this.fieldLevelHelp && this.fieldLevelHelp.length > 0;
    }

    get ariaExpanded() {
        return this._showDropdown ? 'true' : 'false';
    }

    // ─── Public Event Handlers (called from HTML) ────────────────

    handleInputChange(event) {
        this._searchTerm = event.target.value;
        this._hasInteracted = true;
        this._focusedIndex = -1;
        this._message = '';

        clearTimeout(this._debounceTimer);

        if (this._searchTerm.length < this.minSearchLength) {
            this._searchResults = [];
            this._showDropdown = false;
            return;
        }

        this._debounceTimer = setTimeout(() => {
            this._performSearch();
        }, this.debounceDelay);
    }

    handleInputFocus() {
        if (this.disabled) {
            return;
        }
        this._hasFocus = true;
        if (!this._searchHandler && this._options.length > 0) {
            this._filterStaticOptions();
            this._showDropdown = this._searchResults.length > 0;
        } else if (this._searchResults.length > 0) {
            this._showDropdown = true;
        }
    }

    handleInputBlur() {
        this._hasFocus = false;
        setTimeout(() => {
            this._showDropdown = false;
            if (this._hasInteracted && this.required && this._selectedRecords.length === 0) {
                this._showError = true;
            }
        }, 250);
    }

    handleKeyDown(event) {
        if (!this._showDropdown) {
            return;
        }
        const resultCount = this._searchResults.length;

        if (event.key === ARROW_DOWN) {
            event.preventDefault();
            this._focusedIndex = (this._focusedIndex + 1) % resultCount;
        } else if (event.key === ARROW_UP) {
            event.preventDefault();
            this._focusedIndex = this._focusedIndex <= 0
                ? resultCount - 1
                : this._focusedIndex - 1;
        } else if (event.key === ENTER_KEY && this._focusedIndex >= 0) {
            event.preventDefault();
            this._selectRecord(this._searchResults[this._focusedIndex]);
        } else if (event.key === ESCAPE_KEY) {
            event.preventDefault();
            this._showDropdown = false;
            this._focusedIndex = -1;
        }
    }

    handleResultClick(event) {
        const recordId = event.currentTarget.dataset.id;
        const record = this._searchResults.find(r => r.id === recordId);
        if (record) {
            this._selectRecord(record);
        }
    }

    handleRemovePill(event) {
        if (this.disabled) {
            return;
        }
        const recordId = event.currentTarget.dataset.id;
        this._selectedRecords = this._selectedRecords.filter(r => r.id !== recordId);
        this._showError = false;
        this._fireChangeEvent();
    }

    handleClearSingle() {
        if (this.disabled) {
            return;
        }
        this._selectedRecords = [];
        this._searchTerm = '';
        this._searchResults = [];
        this._showError = false;
        this._fireChangeEvent();
        setTimeout(() => {
            const input = this.template.querySelector('.lwc-custom-lookup-input');
            if (input) {
                input.focus();
            }
        }, 100);
    }

    // ─── Private Methods ─────────────────────────────────────────

    _performSearch() {
        if (this._searchHandler) {
            this._isLoading = true;
            this._showDropdown = true;
            const term = this._searchTerm;
            const promise = this._searchHandler(term);
            if (promise && typeof promise.then === 'function') {
                promise
                    .then(results => {
                        if (term !== this._searchTerm) {
                            return;
                        }
                        this._processSearchResults(this._normalizeOptions(results));
                        if (this._searchResults.length === 0) {
                            this._showMessage(this.noResultsMessage);
                        }
                    })
                    .catch(error => {
                        if (term !== this._searchTerm) {
                            return;
                        }
                        this._searchResults = [];
                        this._showMessage(error?.body?.message || 'Search failed. Try again.');
                    })
                    .finally(() => {
                        this._isLoading = false;
                    });
            }
        } else {
            this._filterStaticOptions();
        }
    }

    _showMessage(text) {
        this._message = text;
        this._showDropdown = this._hasFocus;
    }

    _filterStaticOptions() {
        const term = this._searchTerm.toLowerCase();
        let filtered = this._options;
        if (term.length > 0) {
            filtered = this._options.filter(opt =>
                opt.name.toLowerCase().includes(term) ||
                (opt.subtitle && opt.subtitle.toLowerCase().includes(term))
            );
        }
        this._processSearchResults(filtered);
        this._showDropdown = this._searchResults.length > 0;
    }

    _processSearchResults(results) {
        const selectedIds = new Set(this._selectedRecords.map(r => r.id));
        this._searchResults = results.filter(r => !selectedIds.has(r.id));
        this._showDropdown = this._searchResults.length > 0;
        this._focusedIndex = -1;
    }

    _selectRecord(record) {
        if (this.multiSelect) {
            const alreadySelected = this._selectedRecords.some(r => r.id === record.id);
            if (!alreadySelected) {
                this._selectedRecords = [...this._selectedRecords, record];
            }
        } else {
            this._selectedRecords = [record];
        }

        this._searchTerm = '';
        this._searchResults = [];
        this._showDropdown = false;
        this._focusedIndex = -1;
        this._showError = false;
        this._fireChangeEvent();
    }

    _fireChangeEvent() {
        let detail;
        if (this.multiSelect) {
            detail = {
                value: this._selectedRecords.map(r => r.id),
                records: [...this._selectedRecords]
            };
        } else {
            detail = {
                value: this._selectedRecords.length > 0 ? this._selectedRecords[0].id : null,
                record: this._selectedRecords.length > 0 ? { ...this._selectedRecords[0] } : null
            };
        }
        this.dispatchEvent(new CustomEvent('change', { detail }));
    }

    _normalizeOptions(raw) {
        if (!raw || !Array.isArray(raw)) {
            return [];
        }
        return raw.map(item => {
            if (item.key !== undefined && item.value !== undefined) {
                return {
                    id: String(item.key),
                    name: String(item.value),
                    subtitle: item.subtitle || '',
                    icon: item.icon || ''
                };
            }
            if (item.id !== undefined) {
                return {
                    id: String(item.id),
                    name: String(item.name || item.label || item.id),
                    subtitle: item.subtitle || item.email || '',
                    icon: item.icon || ''
                };
            }
            if (item.label !== undefined && item.value !== undefined) {
                return {
                    id: String(item.value),
                    name: String(item.label),
                    subtitle: '',
                    icon: ''
                };
            }
            return null;
        }).filter(Boolean);
    }
}