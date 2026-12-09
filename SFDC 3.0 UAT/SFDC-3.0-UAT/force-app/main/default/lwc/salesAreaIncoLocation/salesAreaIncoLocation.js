import { LightningElement, api, wire } from "lwc";
import { getObjectInfo } from "lightning/uiObjectInfoApi";
import { notifyRecordUpdateAvailable } from "lightning/uiRecordApi";
import SALES_AREA_OBJECT from "@salesforce/schema/Sales_Area__c";
import LOCATION_ID_FIELD from "@salesforce/schema/Sales_Area__c.Inco_Terms_Location_ID_1__c";
import SapIncoLocationPicker from "c/sapIncoLocationPicker";

/**
 * "Select from SAP" action for a Sales Area, placed right under the Dynamic Forms "Billing Information" section,
 * which shows Inco Terms Location and Inco Terms Location ID 1 itself (also in the New modal).
 * Opens sapIncoLocationPicker, which saves the picked LOCNO into Inco Terms Location ID 1 and LOCDESC into Inco Terms Location with updateRecord.
 * Shown only on a saved record, to users who can edit Inco Terms Location ID 1 (object info updateable).
 */
export default class SalesAreaIncoLocation extends LightningElement {
  @api recordId;
  @api objectApiName;

  canSelectFromSap = false;

  @wire(getObjectInfo, { objectApiName: SALES_AREA_OBJECT })
  wiredObjectInfo({ data }) {
    if (data) {
      const info = data.fields[LOCATION_ID_FIELD.fieldApiName];
      this.canSelectFromSap = !!(info && info.updateable);
    }
  }

  get showAction() {
    return this.canSelectFromSap && !!this.recordId;
  }

  async handleSapSearch() {
    const result = await SapIncoLocationPicker.open({
      recordId: this.recordId,
      size: "large",
      label: "Select Inco Terms Location from SAP"
    });
    // The picker saves with updateRecord; also tell the page so the Dynamic Forms fields reload right away
    if (result && result.locno) {
      await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
    }
  }
}