import { LightningElement, api, wire } from 'lwc';
import getProductsByBranch from '@salesforce/apex/ProductsAcrossBranchesController.getProductsByBranch';

export default class ProductsAcrossBranches extends LightningElement {
    @api recordId;

    @wire(getProductsByBranch, { accountId: '$recordId' })
    branches;

    get hasBranches() {
        return this.branches?.data?.length > 0;
    }

    get isEmpty() {
        return this.branches?.data && this.branches.data.length === 0;
    }

    get totalBranchesLabel() {
        const n = this.branches?.data?.length ?? 0;
        return `${n} branch${n === 1 ? '' : 'es'}`;
    }

    get branchSections() {
        const data = this.branches?.data ?? [];
        return data.map(b => ({
            ...b,
            sectionLabel: `${b.branchName}  (${b.products.length})`,
            rows: b.products.map((p, i) => ({
                key: `${b.branchId}-${i}`,
                index: i + 1,
                name: p.name,
                materialNumber: p.materialNumber || '—'
            }))
        }));
    }

    get openSections() {
        return this.branchSections.map(b => b.branchId);
    }

    get errorMessage() {
        const e = this.branches?.error;
        if (!e) return null;
        return e.body?.message || 'Error loading products.';
    }
}