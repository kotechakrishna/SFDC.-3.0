import { LightningElement, api, wire } from 'lwc';

import getProductStock from '@salesforce/apex/ProductStockSearchController.getProductStock';
import getMultiProductStock from '@salesforce/apex/ProductStockSearchController.getMultiProductStock';
import getPlantMapping from '@salesforce/apex/ProductStockSearchController.getPlantMapping';
import getActiveProducts from '@salesforce/apex/ProductStockSearchController.getActiveProducts';

// Datatable columns for record page mode (single product - no material column needed)
const COLUMNS_RECORD_PAGE = [
    { label: 'Plant Name', fieldName: 'plantName', type: 'text' },
    { label: 'Unrestricted Stock', fieldName: 'unrestrictedStock', type: 'number', typeAttributes: { minimumFractionDigits: 1 } }
];

// Datatable columns for tab mode (multi-product - includes material number column)
const COLUMNS_TAB_MODE = [
    { label: 'Material', fieldName: 'productCode', type: 'text' },
    { label: 'Plant Name', fieldName: 'plantName', type: 'text' },
    { label: 'Unrestricted Stock', fieldName: 'unrestrictedStock', type: 'number', typeAttributes: { minimumFractionDigits: 1 } }
];

export default class ProductStockSearch extends LightningElement {
    // Public properties set by record page or app builder
    @api recordId;
    @api objectApiName;

    // Component state variables
    isLoading = false;
    stockData = [];
    plantMap = {};
    productOptions = [];
    selectedProductCodes = [];
    searchTerm = '';
    hasSearched = false;
    errorMessage = ''; // Inline error message displayed in the component

    // Getters for mode detection
    get isRecordPage() { return !!this.recordId; }
    get isTabMode() { return !this.recordId; }
    get columns() { return this.isRecordPage ? COLUMNS_RECORD_PAGE : COLUMNS_TAB_MODE; }
    get hasResults() { return this.stockData.length > 0; }
    get hasError() { return !!this.errorMessage; }
    get isSearchDisabled() { return this.selectedProductCodes.length === 0; }
    get cardTitle() { return 'Plant Based Stock'; }
    get cardIcon() { return 'standard:product'; }

    // Show no-results message only when not loading, no error, and no data
    get noResultsMessage() {
        if (!this.hasSearched) {
            return this.isTabMode ? 'Select products and click "Search Stock" to view plant stock information.' : '';
        }
        return 'No stock data found for the selected product(s).';
    }

    get showNoResults() { return !this.hasResults && !this.isLoading && !this.hasError; }

    // Wire - fetch plant mapping from Manufacturing_Plant global value set
    @wire(getPlantMapping)
    _wiredPlantMapping({ data, error }) {
        if (data) {
            this.plantMap = data;
        } else if (error) {
            this.errorMessage = 'Failed to load plant mapping.';
        }
    }

    // Lifecycle - auto-fetch stock on record page, load product options on tab
    connectedCallback() {
        if (this.isRecordPage) {
            this._fetchRecordPageStock();
        } else {
            this._loadProducts();
        }
    }

    // Event handler - dual listbox selection change
    handleProductSelection(event) {
        this.selectedProductCodes = event.detail.value;
    }

    // Event handler - search term input change for product filtering
    handleSearchTermChange(event) {
        this.searchTerm = event.detail.value;
        this._loadProducts();
    }

    // Event handler - search stock button click
    handleSearchStock() {
        if (this.selectedProductCodes.length === 0) {
            this.errorMessage = 'Please select at least one product.';
            return;
        }
        this._fetchTabModeStock();
    }

    // Event handler - refresh button click
    handleRefresh() {
        if (this.isRecordPage) {
            this._fetchRecordPageStock();
        } else if (this.selectedProductCodes.length > 0) {
            this._fetchTabModeStock();
        }
    }

    // Event handler - dismiss inline error message
    handleCloseError() {
        this.errorMessage = '';
    }

    // Fetch stock for single product on record page using recordId
    _fetchRecordPageStock() {
        this.isLoading = true;
        this.hasSearched = true;
        this.errorMessage = '';
        getProductStock({ productId: this.recordId })
            .then(result => { this._handleResponse(result); })
            .catch(error => { this.errorMessage = error.body?.message ?? 'Failed to fetch product stock.'; })
            .finally(() => { this.isLoading = false; });
    }

    // Fetch stock for multiple products on tab mode using selected product codes
    _fetchTabModeStock() {
        this.isLoading = true;
        this.hasSearched = true;
        this.errorMessage = '';
        getMultiProductStock({ productCodes: this.selectedProductCodes })
            .then(result => { this._handleResponse(result); })
            .catch(error => { this.errorMessage = error.body?.message ?? 'Failed to fetch product stock.'; })
            .finally(() => { this.isLoading = false; });
    }

    // Process callout response - parse on success, show error on failure
    _handleResponse(result) {
        if (result.statusCode === 200) {
            this._parseStockData(result.responseBody);
        } else {
            this.stockData = [];
            this.errorMessage = result.message ?? 'Failed to fetch stock data.';
        }
    }

    // Parse CPI JSON response into flat rows for the datatable
    // Materials and Plants can each be a single object or an array — normalize both to arrays
    _parseStockData(responseBody) {
        try {
            const data = JSON.parse(responseBody);
            const rawMaterials = data?.Materials;
            if (!rawMaterials) { this.stockData = []; return; }

            // Normalize Materials to array (CPI returns object for single, array for multiple)
            const materials = Array.isArray(rawMaterials) ? rawMaterials : [rawMaterials];
            const rows = [];
            let rowId = 0;

            // Iterate each material and its plant-level stock entries
            for (const mat of materials) {
                const materialCode = mat.Material ? mat.Material.replace(/^0+/, '') : '';
                const rawPlants = mat.Plants;
                if (!rawPlants) { continue; }

                // Normalize Plants to array (CPI returns object for single, array for multiple)
                const plants = Array.isArray(rawPlants) ? rawPlants : [rawPlants];

                // Map each plant entry to a datatable row, resolving plant name from global value set
                for (const plant of plants) {
                    const plantCode = plant.Plant_Code ?? '';
                    const plantName = this.plantMap[plantCode] ?? plantCode;
                    const stock = parseFloat(plant.Unrestricted_Stock) || 0;
                    rows.push({ id: rowId++, productCode: materialCode, plantCode, plantName, unrestrictedStock: stock });
                }
            }

            this.stockData = rows;
        } catch (e) {
            this.stockData = [];
            this.errorMessage = 'Failed to parse stock data response.';
        }
    }

    // Load active products for dual-listbox options in tab mode
    _loadProducts() {
        getActiveProducts({ searchTerm: this.searchTerm })
            .then(result => {
                this.productOptions = result.map(prod => ({
                    label: prod.name + (prod.productCode ? ' (' + prod.productCode + ')' : ''),
                    value: prod.productCode
                }));
            })
            .catch(() => { this.productOptions = []; });
    }
}