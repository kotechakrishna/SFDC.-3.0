/**
 * Backing controller of the EmailPicklistLabel Visualforce component: turns a stored picklist
 * value (e.g. plant code 9110) into its label for email templates. Reuses
 * GenericUtility.getPicklistValueToLabelMap; unknown object/field/value falls back to the value.
 */
public with sharing class EmailPicklistLabelController {
    public String objectApiName { get; set; }
    public String fieldApiName { get; set; }
    public String storedValue { get; set; }
    public String fallbackText { get; set; }

    public String label {
        get {
            if (String.isBlank(storedValue)) {
                return fallbackText == null ? '' : fallbackText;
            }
            Schema.SObjectField field = resolveField();
            if (field == null) {
                return storedValue;
            }
            String picklistLabel = GenericUtility.getPicklistValueToLabelMap(field).get(storedValue);
            return String.isBlank(picklistLabel) ? storedValue : picklistLabel;
        }
    }

    private Schema.SObjectField resolveField() {
        if (String.isBlank(objectApiName) || String.isBlank(fieldApiName)) {
            return null;
        }
        Schema.SObjectType objectType = Schema.getGlobalDescribe().get(objectApiName);
        return objectType == null ? null : objectType.getDescribe().fields.getMap().get(fieldApiName);
    }
}