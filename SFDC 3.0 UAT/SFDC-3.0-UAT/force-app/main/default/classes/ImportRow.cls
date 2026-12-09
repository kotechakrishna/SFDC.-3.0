/**
 * ImportRow
 * ---------
 * One uploaded file row as delivered by the generic import LWC: a row number
 * plus every mapped column keyed by its Salesforce field API name. All access
 * is case-insensitive so callers never depend on the exact casing the client
 * produced from a field-set describe.
 */
public class ImportRow {
    @AuraEnabled public Integer rowNumber;
    @AuraEnabled public Map<String, String> otherFields;
    // Set only for the importRecords() commit call, for a row the user already
    // saw flagged as a duplicate: 'CreateAnyway' inserts it anyway, anything
    // else (including blank) discards it.
    @AuraEnabled public String duplicateAction;

    public String get(String apiName) {
        if (otherFields == null || apiName == null) {
            return null;
        }
        for (String key : otherFields.keySet()) {
            if (key.equalsIgnoreCase(apiName)) {
                return otherFields.get(key);
            }
        }
        return null;
    }

    public void put(String apiName, String value) {
        if (otherFields == null) {
            otherFields = new Map<String, String>();
        }
        for (String key : otherFields.keySet()) {
            if (key.equalsIgnoreCase(apiName)) {
                otherFields.put(key, value);
                return;
            }
        }
        otherFields.put(apiName, value);
    }
}