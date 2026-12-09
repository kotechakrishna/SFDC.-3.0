import LightningModal from 'lightning/modal';
import { api } from 'lwc';

/**
 * "New Sales Area" popup opened by salesAreaModalInvoker (New button on the Account's Sales Areas related list).
 * Hosts salesAreaWithPartnerFunctions in create mode for the given Account.
 *
 * open({ parentId }) resolves to { recordId } after Save, otherwise to undefined
 * (form Cancel, Esc or the close button).
 */
export default class SalesAreaModal extends LightningModal {

    // Account the new Sales Area is created for
    @api parentId;

    handleSaved(event) {
        this.close({ recordId: event.detail?.recordId });
    }

    handleCancelled() {
        this.close();
    }
}