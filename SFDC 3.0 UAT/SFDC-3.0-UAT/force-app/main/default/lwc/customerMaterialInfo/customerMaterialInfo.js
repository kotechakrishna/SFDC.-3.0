import { LightningElement, api } from 'lwc';

import getCustomerMaterialInfo from '@salesforce/apex/CustomerMaterialInfoController.getCustomerMaterialInfo';
import getCustomerMaterialInfoByCustomerNumber from '@salesforce/apex/CustomerMaterialInfoController.getCustomerMaterialInfoByCustomerNumber';

// Datatable columns - one per element of the XSD row type ZGBSDST_SFDC_CUST_MAT_INFO
const COLUMNS = [
    {
        label: 'Customer Number',
        fieldName: 'kunnr',
        type: 'text',
        initialWidth: 140,
        wrapText: true
    },
    {
        label: 'Sales Organization',
        fieldName: 'vkorg',
        type: 'text',
        initialWidth: 145,
        wrapText: true
    },
    {
        label: 'Distribution Channel',
        fieldName: 'vtweg',
        type: 'text',
        initialWidth: 155,
        wrapText: true
    },
    {
        label: 'Material Number',
        fieldName: 'matnr',
        type: 'text',
        initialWidth: 165,
        wrapText: true
    },
    {
        label: 'Material Description',
        fieldName: 'maktx',
        type: 'text',
        initialWidth: 180,
        wrapText: true
    },
    {
        label: 'Customer Material Number',
        fieldName: 'kdmat',
        type: 'text',
        initialWidth: 180,
        wrapText: true
    },
    {
        label: 'Customer Material Description',
        fieldName: 'postx',
        type: 'text',
        initialWidth: 210,
        wrapText: true
    }
];

export default class CustomerMaterialInfo extends LightningElement {
    // Public properties set by record page or app builder
    @api recordId;
    @api objectApiName;

    // Component state variables
    isLoading = false;
    materialData = [];
    customerNumber = '';
    hasSearched = false;
    errorMessage = ''; // Inline error message displayed in the component
    isModalOpen = false; // Expanded view modal visibility
    _focusModal = false; // Set on open so renderedCallback focuses the modal

    // Getters for mode detection
    get isRecordPage() { return !!this.recordId; }
    get isTabMode() { return !this.recordId; }
    get columns() { return COLUMNS; }
    get hasResults() { return this.materialData.length > 0; }
    get hasError() { return !!this.errorMessage; }
    get isSearchDisabled() { return !this.customerNumber || this.customerNumber.trim().length === 0; }
    get cardTitle() { return 'Customer Material Info'; }
    get cardIcon() { return 'standard:account'; }

    // Modal table height - wrapped header + one line per row + horizontal scrollbar allowance, capped at 60vh
    get modalTableStyle() {
        return `height: min(60vh, calc(4rem + ${this.materialData.length} * 2.25rem + 1rem));`;
    }

    // Show no-results message only when not loading, no error, and no data
    get noResultsMessage() {
        if (!this.hasSearched) {
            return this.isTabMode ? 'Enter a customer number and click "Search" to view customer material info.' : '';
        }
        return 'No customer material info found for this customer.';
    }

    get showNoResults() { return !this.hasResults && !this.isLoading && !this.hasError; }

    // Lifecycle - auto-fetch on record page; tab mode waits for user input
    connectedCallback() {
        if (this.isRecordPage) {
            this._fetchRecordPageData();
        }
    }

    // Event handler - customer number input change
    handleCustomerNumberChange(event) {
        this.customerNumber = event.detail.value;
    }

    // Event handler - Enter key in the search box triggers the search
    handleKeyUp(event) {
        if (event.key === 'Enter' && !this.isSearchDisabled) {
            this.handleSearch();
        }
    }

    // Event handler - search button click
    handleSearch() {
        if (this.isSearchDisabled) {
            this.errorMessage = 'Please enter a customer number.';
            return;
        }
        this._fetchTabModeData();
    }

    // Event handler - refresh button click
    handleRefresh() {
        if (this.isRecordPage) {
            this._fetchRecordPageData();
        } else if (!this.isSearchDisabled) {
            this._fetchTabModeData();
        }
    }

    // Event handler - dismiss inline error message
    handleCloseError() {
        this.errorMessage = '';
    }

    // Event handler - expand button click opens the expanded view modal
    handleExpand() {
        this.isModalOpen = true;
        this._focusModal = true;
    }

    // Lifecycle - move focus into the modal once it renders so Escape closes it
    renderedCallback() {
        if (this._focusModal) {
            this._focusModal = false;
            this.template.querySelector('section.slds-modal')?.focus();
        }
    }

    // Event handler - close (X) button click closes the expanded view modal
    handleCloseModal() {
        this.isModalOpen = false;
    }

    // Event handler - Escape key closes the expanded view modal
    handleModalKeyDown(event) {
        if (event.key === 'Escape') {
            this.handleCloseModal();
        }
    }

    // Fetch customer material info for the Account on the record page using recordId
    _fetchRecordPageData() {
        this.isLoading = true;
        this.hasSearched = true;
        this.errorMessage = '';
        getCustomerMaterialInfo({ accountId: this.recordId })
            .then(result => { this._handleResponse(result); })
            .catch(error => { this.errorMessage = error.body?.message ?? 'Failed to fetch customer material info.'; })
            .finally(() => { this.isLoading = false; });
    }

    // Fetch customer material info for the customer number typed in tab mode
    _fetchTabModeData() {
        this.isLoading = true;
        this.hasSearched = true;
        this.errorMessage = '';
        getCustomerMaterialInfoByCustomerNumber({ customerNumber: this.customerNumber.trim() })
            .then(result => { this._handleResponse(result); })
            .catch(error => { this.errorMessage = error.body?.message ?? 'Failed to fetch customer material info.'; })
            .finally(() => { this.isLoading = false; });
    }

    // Process callout response - map typed items on success, show error on failure
    _handleResponse(result) {
        if (result.statusCode === 200) {
            this._mapItems(result.items);
        } else {
            this.materialData = [];
            this.errorMessage = result.message ?? 'Failed to fetch customer material info.';
        }
    }

    // Map the typed CustomerMaterialInfoWrapper.Item rows (XSD element names) into datatable rows
    _mapItems(items) {
        try {
            const rows = Array.isArray(items) ? items : [];
            this.materialData = rows.map((item, index) => ({
                id: index,
                kunnr: item.KUNNR ?? '',
                vkorg: item.VKORG ?? '',
                vtweg: item.VTWEG ?? '',
                matnr: item.MATNR ?? '',
                maktx: item.MAKTX ?? '',
                kdmat: item.KDMAT ?? '',
                postx: item.POSTX ?? ''
            }));
        } catch (e) {
            this.materialData = [];
            this.errorMessage = 'Failed to parse customer material info response.';
        }
    }
}