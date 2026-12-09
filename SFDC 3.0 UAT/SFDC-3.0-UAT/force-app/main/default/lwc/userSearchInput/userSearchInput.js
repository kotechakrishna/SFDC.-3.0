import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import searchOwners from '@salesforce/apex/GenericOwnerManagerController.searchOwners';

const SEARCH_DELAY = 300;
const MIN_SEARCH_LENGTH = 2;
const BLUR_CLOSE_DELAY = 200;
const OWNER_TYPE_QUEUE = 'Queue';

/**
 * Reusable searchable owner combobox. Used by genericOwnerManager for the global "New Owner"
 * reassignment target and the "current owner" record filter (the BKR-style picker) - the
 * row-level "New Owner" in the datatable uses a native lightning-record-picker instead (see
 * ownerSearchCell), not this component, since it renders more reliably inside Quick Action
 * modals. The dropdown here is a plain position:absolute list anchored to the combobox's own
 * wrapper (see userSearchInput.css); both remaining usages sit in a normal, unclipped layout.
 *
 * ownerType ("User" or "Queue") and objectApiName together select what searchOwners searches:
 * active Users, or Queues applicable to objectApiName. Fires "ownerselect" with
 * { ownerId, ownerName } (both null when the selection is cleared).
 */
export default class UserSearchInput extends LightningElement {
    @api label = 'Owner';
    @api placeholder = 'Search...';
    @api inputId = 'user-search-input';
    @api hideLabel = false;
    @api ownerType = 'User';
    @api objectApiName;

    // Setter (not a plain field) so disabling mid-search also closes any open dropdown instead
    // of leaving a stale, unusable suggestion list visible over a now-disabled input.
    _disabled = false;
    @api
    get disabled() {
        return this._disabled;
    }
    set disabled(value) {
        this._disabled = value;
        if (value) {
            this.showDropdown = false;
        }
    }

    searchTerm = '';
    suggestions = [];
    showDropdown = false;
    isSearching = false;
    selectedOwnerId;
    selectedOwnerName = '';

    searchTimeout;
    blurTimeout;
    scrollHandler;

    connectedCallback() {
        // Capture-phase so scrolling any ancestor container closes the dropdown too, not just
        // window-level scrolling.
        this.scrollHandler = () => {
            if (this.showDropdown) {
                this.showDropdown = false;
            }
        };
        window.addEventListener('scroll', this.scrollHandler, true);
    }

    get hasSuggestions() {
        return this.suggestions.length > 0;
    }

    get showLabel() {
        return !this.hideLabel;
    }

    get isQueueType() {
        return this.ownerType === OWNER_TYPE_QUEUE;
    }

    get noResultsText() {
        return this.isQueueType ? 'No queues found' : 'No active users found';
    }

    get resultIconName() {
        return this.isQueueType ? 'standard:queue' : 'standard:user';
    }

    handleInput(event) {
        if (this.disabled) {
            return;
        }
        this.searchTerm = event.target.value;
        if (this.selectedOwnerId) {
            this.selectedOwnerId = undefined;
            this.selectedOwnerName = '';
            this.dispatchSelect(null, null);
        }

        window.clearTimeout(this.searchTimeout);
        const term = this.searchTerm.trim();
        if (term.length < MIN_SEARCH_LENGTH) {
            this.suggestions = [];
            this.showDropdown = false;
            return;
        }

        this.searchTimeout = window.setTimeout(() => {
            this.isSearching = true;
            searchOwners({ objectApiName: this.objectApiName, ownerType: this.ownerType, searchTerm: term })
                .then((results) => {
                    this.suggestions = results;
                    this.showDropdown = true;
                })
                .catch((error) => {
                    this.suggestions = [];
                    this.showDropdown = false;
                    this.showToast('Error', this.reduceError(error), 'error');
                })
                .finally(() => {
                    this.isSearching = false;
                });
        }, SEARCH_DELAY);
    }

    handleFocus() {
        if (this.disabled) {
            return;
        }
        if (this.hasSuggestions) {
            this.showDropdown = true;
        }
    }

    handleBlur() {
        this.blurTimeout = window.setTimeout(() => {
            this.showDropdown = false;
        }, BLUR_CLOSE_DELAY);
    }

    get comboboxClass() {
        // gom-lookup-wrapper is the actual positioning context for the dropdown (see
        // userSearchInput.css) - a name that exists nowhere in Salesforce's own global SLDS
        // framework stylesheet, so there is no selector for it to collide with. The slds-* classes
        // stay only for SLDS's visual combobox styling (borders, focus ring, spacing), never relied
        // on for positioning.
        const base = 'slds-combobox slds-dropdown-trigger slds-dropdown-trigger_click gom-lookup-wrapper';
        return this.showDropdown ? `${base} slds-is-open` : base;
    }

    handleSelect(event) {
        this.selectedOwnerId = event.currentTarget.dataset.id;
        this.selectedOwnerName = event.currentTarget.dataset.name;
        this.searchTerm = this.selectedOwnerName;
        this.showDropdown = false;
        this.suggestions = [];
        this.dispatchSelect(this.selectedOwnerId, this.selectedOwnerName);
    }

    handleClearClick() {
        this.clear();
        this.dispatchSelect(null, null);
    }

    /** Resets the input to empty with no selection; callable by the parent via a template ref. */
    @api
    clear() {
        this.selectedOwnerId = undefined;
        this.selectedOwnerName = '';
        this.searchTerm = '';
        this.suggestions = [];
        this.showDropdown = false;
    }

    dispatchSelect(ownerId, ownerName) {
        this.dispatchEvent(new CustomEvent('ownerselect', { detail: { ownerId, ownerName } }));
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    // Mirrors genericOwnerManager.js's reduceError - surfaces the actual AuraHandledException
    // message from Apex (e.g. "Error searching owners: ...") instead of a generic message, so a
    // failed search tells the user what actually went wrong instead of just quietly showing no
    // results.
    reduceError(error) {
        if (error && error.body && error.body.message) {
            return error.body.message;
        }
        return 'An unknown error occurred while searching.';
    }

    disconnectedCallback() {
        window.clearTimeout(this.searchTimeout);
        window.clearTimeout(this.blurTimeout);
        window.removeEventListener('scroll', this.scrollHandler, true);
    }
}