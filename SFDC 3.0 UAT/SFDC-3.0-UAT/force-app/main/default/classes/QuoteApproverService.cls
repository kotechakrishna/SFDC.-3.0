/**
 * Quote approvers from the approver matrix (MOM item 1, 28-Oct-2026).
 *
 * Reads the active User_Matrix__c row with ObjectName = Quote for the quote's LOB (Opportunity
 * LoB__c, same values as the matrix) and the customer's country (Opportunity Account Country__c,
 * matched on the matrix country code or its label). Approver1 / 2 / 3 of that row become
 * Quote.LOB_Approver_1__c / 2 / 3 exactly as maintained, and the Quote_Approval step sends the
 * request to each of them (all must approve). Runs without sharing so every submitter can read the matrix.
 */
public without sharing class QuoteApproverService {

    public class Approvers {
        @AuraEnabled public Id approver1Id { get; set; }
        @AuraEnabled public String approver1Name { get; set; }
        @AuraEnabled public Id approver2Id { get; set; }
        @AuraEnabled public String approver2Name { get; set; }
        @AuraEnabled public Id approver3Id { get; set; }
        @AuraEnabled public String approver3Name { get; set; }
        @AuraEnabled public String lob { get; set; }
        @AuraEnabled public String country { get; set; }
        @AuraEnabled public String matrixRow { get; set; }
        /** Set when no approver is maintained - shown to the submitter. */
        @AuraEnabled public String message { get; set; }
        @AuraEnabled public Boolean found { get; set; }
    }

    /** Approvers for a quote (nothing is saved). */
    public static Approvers resolve(Id quoteId) {
        Quote q = [
            SELECT Id, Opportunity.LoB__c, Opportunity.Account.Country__c
            FROM Quote WHERE Id = :quoteId
        ];
        Approvers a = new Approvers();
        a.lob = q.Opportunity?.LoB__c;
        String rawCountry = q.Opportunity?.Account?.Country__c;
        a.country = countryCode(rawCountry);
        a.found = false;
        if (String.isBlank(a.lob) || String.isBlank(a.country)) {
            a.message = 'The quote approver cannot be found: the Opportunity has no LOB or the customer has no country.';
            return a;
        }
        List<User_Matrix__c> rows = [
            SELECT Name, Approver1__c, Approver1__r.Name, Approver1__r.IsActive,
                   Approver2__c, Approver2__r.Name, Approver2__r.IsActive,
                   Approver3__c, Approver3__r.Name, Approver3__r.IsActive
            FROM User_Matrix__c
            WHERE ObjectName__c = 'Quote' AND IsActive__c = true AND LOB__c = :a.lob AND Country__c = :a.country
        ];
        if (rows.size() == 1) {
            User_Matrix__c r = rows[0];
            if (r.Approver1__c == null || r.Approver1__r.IsActive != true) {
                a.message = 'No quote approver is maintained in the approver matrix (User Matrix, Object = Quote) for LOB "' +
                            a.lob + '" and country "' + (String.isBlank(rawCountry) ? a.country : rawCountry) + '". Ask the administrator to add it.';
                return a;
            }
            a.matrixRow = r.Name;
            a.approver1Id = r.Approver1__c;
            a.approver1Name = r.Approver1__r.Name;
            a.approver2Id = r.Approver2__c;
            a.approver2Name = r.Approver2__r?.Name;
            a.approver3Id = r.Approver3__c;
            a.approver3Name = r.Approver3__r?.Name;
            if ((r.Approver2__c != null && r.Approver2__r.IsActive != true) || (r.Approver3__c != null && r.Approver3__r.IsActive != true)) {
                a.message = 'Approver matrix row ' + r.Name + ' has an inactive user as approver. Ask the administrator to correct it.';
                return a;
            }
            a.found = true;
            return a;
        }
        // 0 or 2+ rows: fall back to running user's manager
        return resolveManagerFallback(a);
    }

    /** Falls back to the running user's manager as Approver 1. */
    private static Approvers resolveManagerFallback(Approvers a) {
        Id managerId = [SELECT ManagerId FROM User WHERE Id = :UserInfo.getUserId()].ManagerId;
        if (managerId != null) {
            User mgr = [SELECT Id, Name, IsActive FROM User WHERE Id = :managerId];
            if (mgr.IsActive) {
                a.approver1Id = mgr.Id;
                a.approver1Name = mgr.Name;
                a.found = true;
            } else {
                a.message = 'Your manager (' + mgr.Name + ') is inactive. Contact the administrator.';
            }
        } else {
            a.message = 'No single approver found in the matrix and no manager is configured for your user. Contact the administrator.';
        }
        return a;
    }

    /**
     * Writes the approvers on the quote before submission, exactly as in the matrix row (blank
     * approver 2 / 3 stay blank; the approval step skips empty fields).
     */
    public static Approvers assign(Id quoteId) {
        Approvers a = resolve(quoteId);
        if (a.found) {
            update new Quote(
                Id = quoteId,
                LOB_Approver_1__c = a.approver1Id,
                LOB_Approver_2__c = a.approver2Id,
                LOB_Approver_3__c = a.approver3Id
            );
        }
        return a;
    }

    /** Matrix country code for a customer country stored as code ('IN') or name ('India'). */
    public static String countryCode(String raw) {
        if (String.isBlank(raw)) {
            return null;
        }
        String r = raw.trim();
        for (Schema.PicklistEntry e : User_Matrix__c.Country__c.getDescribe().getPicklistValues()) {
            if (e.getValue().equalsIgnoreCase(r) || e.getLabel().equalsIgnoreCase(r)) {
                return e.getValue();
            }
        }
        return null;
    }
}