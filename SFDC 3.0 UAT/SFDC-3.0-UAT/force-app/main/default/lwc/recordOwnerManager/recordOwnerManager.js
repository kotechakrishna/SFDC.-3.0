import { LightningElement, api, track, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getInitData from '@salesforce/apex/RecordOwnerManagerController.getInitData';
import updateRecordOwners from '@salesforce/apex/RecordOwnerManagerController.updateRecordOwners';
import searchUsers from '@salesforce/apex/RecordOwnerManagerController.searchUsers';

const DEFAULT_COLUMNS = {
    Account: [
        { label: 'Account Name', fieldName: 'Name', soqlPath: 'Name' },
        { label: 'Owner', fieldName: 'OwnerName', soqlPath: 'Owner.Name' }
    ],
    Lead: [
        { label: 'Lead Name', fieldName: 'Name', soqlPath: 'Name' },
        { label: 'Record Type', fieldName: 'RecordTypeName', soqlPath: 'RecordType.Name' },
        { label: 'Owner', fieldName: 'OwnerName', soqlPath: 'Owner.Name' },
        { label: 'Status', fieldName: 'Status', soqlPath: 'Status', isStatus: true }
    ],
    Opportunity: [
        { label: 'Opportunity Name', fieldName: 'Name', soqlPath: 'Name' },
        { label: 'Stage', fieldName: 'StageName', soqlPath: 'StageName', isStatus: true },
        { label: 'Owner', fieldName: 'OwnerName', soqlPath: 'Owner.Name' },
        { label: 'Amount', fieldName: 'Amount', soqlPath: 'Amount' }
    ]
};

const SUCCESS_KEYWORDS = ['closed won', 'converted', 'qualified', 'active'];
const ERROR_KEYWORDS = ['closed lost', 'unqualified', 'disqualified'];
const WARNING_KEYWORDS = ['working', 'open', 'nurturing', 'contacted'];

const SEARCH_DELAY = 300;
const MIN_SEARCH_LENGTH = 2;

function getStatusBadgeClass(value) {
    if (!value) {
        return 'slds-badge';
    }
    const normalized = String(value).toLowerCase();
    if (SUCCESS_KEYWORDS.some((keyword) => normalized.includes(keyword))) {
        return 'slds-badge slds-theme_success';
    }
    if (ERROR_KEYWORDS.some((keyword) => normalized.includes(keyword))) {
        return 'slds-badge slds-theme_error';
    }
    if (WARNING_KEYWORDS.some((keyword) => normalized.includes(keyword))) {
        return 'slds-badge slds-theme_warning';
    }
    return 'slds-badge slds-theme_info';
}

export default class RecordOwnerManager extends LightningElement {
    @api objectApiName = 'Account';
    @api columnsConfig;

    @track tableRows = [];
    @track objectLabel = '';
    @track hasBulkPermission = false;
    @track isLoading = true;
    @track globalReassignChecked = false;
    @track globalSearchTerm = '';
    @track globalSuggestions = [];
    @track globalShowDropdown = false;
    @track globalIsSearching = false;

    globalOwnerId;
    globalOwnerName = '';
    rowSearchTimeouts = {};
    globalSearchTimeout;
    wiredRecordsResult;

    get columnDefs() {
        if (this.columnsConfig) {
            try {
                const parsed = JSON.parse(this.columnsConfig);
                if (Array.isArray(parsed) && parsed.length) {
                    return this.normalizeColumns(parsed);
                }
            } catch (e) {
                // fall through to built-in defaults if the provided JSON is malformed
            }
        }
        const defaults = DEFAULT_COLUMNS[this.objectApiName] || [
            { label: 'Name', fieldName: 'Name', soqlPath: 'Name' }
        ];
        return this.normalizeColumns(defaults);
    }

    normalizeColumns(cols) {
        const normalized = cols.map((col) => ({ soqlPath: col.fieldName, ...col }));
        const hasOwnerColumn = normalized.some((col) => col.fieldName === 'OwnerName');
        if (!hasOwnerColumn) {
            normalized.push({ label: 'Owner', fieldName: 'OwnerName', soqlPath: 'Owner.Name' });
        }
        return normalized;
    }

    get fieldPathsForWire() {
        const paths = new Set(this.columnDefs.map((col) => col.soqlPath));
        return Array.from(paths);
    }

    @wire(getInitData, { objectApiName: '$objectApiName', fieldPaths: '$fieldPathsForWire' })
    wiredInit(result) {
        this.wiredRecordsResult = result;
        const { data, error } = result;
        this.isLoading = false;
        if (data) {
            this.objectLabel = data.objectLabel;
            this.hasBulkPermission = data.hasBulkPermission;
            this.tableRows = this.buildTableRows(data.records || []);
        } else if (error) {
            this.tableRows = [];
            this.showToast('Error', this.reduceError(error), 'error');
        }
    }

    buildTableRows(records) {
        const columnDefs = this.columnDefs;
        return records.map((record) => {
            const cells = columnDefs.map((col) => {
                const value = this.resolvePath(record, col.soqlPath);
                return {
                    key: col.fieldName,
                    value,
                    isStatus: !!col.isStatus,
                    badgeClass: col.isStatus ? getStatusBadgeClass(value) : ''
                };
            });
            const ownerCell = cells.find((cell) => cell.key === 'OwnerName');
            return {
                Id: record.Id,
                OwnerName: ownerCell ? ownerCell.value : '',
                cells,
                isSelected: false,
                rowOwnerId: null,
                rowOwnerName: '',
                rowSearchTerm: '',
                rowSuggestions: [],
                rowShowDropdown: false,
                rowIsSearching: false
            };
        });
    }

    resolvePath(record, path) {
        if (!path) {
            return '';
        }
        const parts = path.split('.');
        let value = record;
        for (let i = 0; i < parts.length; i += 1) {
            if (value === null || value === undefined) {
                return '';
            }
            value = value[parts[i]];
        }
        return value === null || value === undefined ? '' : value;
    }

    get pageTitle() {
        return this.objectLabel ? `${this.objectLabel} Owner Manager` : 'Owner Manager';
    }

    get recordCount() {
        return this.tableRows.length;
    }

    get hasRecords() {
        return this.recordCount > 0;
    }

    get selectedRows() {
        return this.tableRows.filter((row) => row.isSelected);
    }

    get allSelected() {
        return this.hasRecords && this.selectedRows.length === this.tableRows.length;
    }

    get currentOwnerSummary() {
        const rows = this.selectedRows;
        if (!rows.length) {
            return '—';
        }
        const distinctOwners = new Set(rows.map((row) => row.OwnerName || 'Unassigned'));
        return distinctOwners.size === 1 ? rows[0].OwnerName || 'Unassigned' : 'Multiple Owners';
    }

    get newOwnerSummary() {
        if (this.globalReassignChecked && this.globalOwnerId) {
            return this.globalOwnerName;
        }
        const withOwner = this.selectedRows.filter((row) => row.rowOwnerId);
        if (!withOwner.length) {
            return '—';
        }
        const distinct = new Set(withOwner.map((row) => row.rowOwnerId));
        return distinct.size === 1 ? withOwner[0].rowOwnerName : 'Multiple';
    }

    get globalHasSelection() {
        return !!this.globalOwnerId;
    }

    get globalHasSuggestions() {
        return this.globalSuggestions && this.globalSuggestions.length > 0;
    }

    get globalComboboxClass() {
        const base = 'slds-combobox slds-dropdown-trigger slds-dropdown-trigger_click';
        return this.globalShowDropdown ? `${base} slds-is-open` : base;
    }

    // ---- row / global selection ----

    handleSelectAllChange(event) {
        const checked = event.target.checked;
        this.tableRows = this.tableRows.map((row) => ({ ...row, isSelected: checked }));
        if (!checked) {
            this.globalReassignChecked = false;
        }
    }

    handleRowCheckboxChange(event) {
        const rowId = event.currentTarget.dataset.id;
        const checked = event.target.checked;
        this.tableRows = this.tableRows.map((row) => (row.Id === rowId ? { ...row, isSelected: checked } : row));
        if (this.globalReassignChecked && !this.allSelected) {
            this.globalReassignChecked = false;
        }
    }

    handleGlobalReassignChange(event) {
        this.globalReassignChecked = event.target.checked;
        if (this.globalReassignChecked) {
            this.tableRows = this.tableRows.map((row) => ({ ...row, isSelected: true }));
        }
    }

    // ---- global owner lookup ----

    handleGlobalSearchInput(event) {
        this.globalSearchTerm = event.target.value;
        this.globalOwnerId = null;

        window.clearTimeout(this.globalSearchTimeout);
        const term = this.globalSearchTerm;
        if (!term || term.length < MIN_SEARCH_LENGTH) {
            this.globalSuggestions = [];
            this.globalShowDropdown = false;
            return;
        }

        this.globalSearchTimeout = window.setTimeout(() => {
            this.globalIsSearching = true;
            searchUsers({ searchTerm: term })
                .then((result) => {
                    this.globalSuggestions = result;
                    this.globalShowDropdown = true;
                })
                .catch(() => {
                    this.globalSuggestions = [];
                })
                .finally(() => {
                    this.globalIsSearching = false;
                });
        }, SEARCH_DELAY);
    }

    handleGlobalFocus() {
        if (this.globalHasSuggestions) {
            this.globalShowDropdown = true;
        }
    }

    handleGlobalBlur() {
        window.setTimeout(() => {
            this.globalShowDropdown = false;
        }, 200);
    }

    handleGlobalSelect(event) {
        const userId = event.currentTarget.dataset.id;
        const userName = event.currentTarget.dataset.name;
        this.globalOwnerId = userId;
        this.globalOwnerName = userName;
        this.globalSearchTerm = userName;
        this.globalShowDropdown = false;
        this.globalSuggestions = [];
    }

    handleGlobalClear() {
        this.globalOwnerId = null;
        this.globalOwnerName = '';
        this.globalSearchTerm = '';
        this.globalSuggestions = [];
        this.globalShowDropdown = false;
    }

    // ---- row-level owner lookup ----

    handleRowSearchInput(event) {
        const rowId = event.currentTarget.dataset.id;
        const term = event.target.value;
        this.updateRow(rowId, { rowSearchTerm: term, rowOwnerId: null });

        window.clearTimeout(this.rowSearchTimeouts[rowId]);
        if (!term || term.length < MIN_SEARCH_LENGTH) {
            this.updateRow(rowId, { rowSuggestions: [], rowShowDropdown: false });
            return;
        }

        this.rowSearchTimeouts[rowId] = window.setTimeout(() => {
            this.updateRow(rowId, { rowIsSearching: true });
            searchUsers({ searchTerm: term })
                .then((result) => {
                    this.updateRow(rowId, { rowSuggestions: result, rowShowDropdown: true, rowIsSearching: false });
                })
                .catch(() => {
                    this.updateRow(rowId, { rowSuggestions: [], rowIsSearching: false });
                });
        }, SEARCH_DELAY);
    }

    handleRowFocus(event) {
        const rowId = event.currentTarget.dataset.id;
        const row = this.tableRows.find((r) => r.Id === rowId);
        if (row && row.rowSuggestions.length) {
            this.updateRow(rowId, { rowShowDropdown: true });
        }
    }

    handleRowBlur(event) {
        const rowId = event.currentTarget.dataset.id;
        window.setTimeout(() => {
            this.updateRow(rowId, { rowShowDropdown: false });
        }, 200);
    }

    handleRowSelect(event) {
        const rowId = event.currentTarget.dataset.rowId;
        const userId = event.currentTarget.dataset.id;
        const userName = event.currentTarget.dataset.name;
        this.updateRow(rowId, {
            rowOwnerId: userId,
            rowOwnerName: userName,
            rowSearchTerm: userName,
            rowShowDropdown: false,
            rowSuggestions: []
        });
    }

    handleRowClear(event) {
        const rowId = event.currentTarget.dataset.id;
        this.updateRow(rowId, {
            rowOwnerId: null,
            rowOwnerName: '',
            rowSearchTerm: '',
            rowSuggestions: [],
            rowShowDropdown: false
        });
    }

    updateRow(rowId, changes) {
        this.tableRows = this.tableRows.map((row) => (row.Id === rowId ? { ...row, ...changes } : row));
    }

    // ---- save / cancel ----

    handleCancel() {
        this.resetSelections();
    }

    resetSelections() {
        this.globalReassignChecked = false;
        this.globalOwnerId = null;
        this.globalOwnerName = '';
        this.globalSearchTerm = '';
        this.globalSuggestions = [];
        this.globalShowDropdown = false;
        this.tableRows = this.tableRows.map((row) => ({
            ...row,
            isSelected: false,
            rowOwnerId: null,
            rowOwnerName: '',
            rowSearchTerm: '',
            rowSuggestions: [],
            rowShowDropdown: false
        }));
    }

    handleSave() {
        let assignments = [];

        if (this.globalReassignChecked) {
            if (!this.globalOwnerId) {
                this.showToast('Warning', 'Please select a user for bulk reassignment.', 'warning');
                return;
            }
            const selectedIds = this.selectedRows.map((row) => row.Id);
            if (!selectedIds.length) {
                this.showToast('Warning', 'Please select at least one record.', 'warning');
                return;
            }
            assignments = selectedIds.map((id) => ({ recordId: id, ownerId: this.globalOwnerId }));
        } else {
            assignments = this.tableRows
                .filter((row) => row.rowOwnerId)
                .map((row) => ({ recordId: row.Id, ownerId: row.rowOwnerId }));
            if (!assignments.length) {
                this.showToast('Warning', 'Select a new owner for at least one record.', 'warning');
                return;
            }
        }

        this.isLoading = true;
        updateRecordOwners({ objectApiName: this.objectApiName, assignments })
            .then(() => {
                this.showToast('Success', `${this.objectLabel} owner(s) updated successfully.`, 'success');
                this.resetSelections();
                return refreshApex(this.wiredRecordsResult);
            })
            .catch((error) => {
                this.showToast('Error', this.reduceError(error), 'error');
            })
            .finally(() => {
                this.isLoading = false;
            });
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    reduceError(error) {
        if (error && error.body && error.body.message) {
            return error.body.message;
        }
        return 'An unknown error occurred.';
    }
}