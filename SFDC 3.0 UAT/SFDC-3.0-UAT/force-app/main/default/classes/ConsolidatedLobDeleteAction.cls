// Called from Before_Account_Delete. Salesforce passes every Branch Account deleted in the same
// batch in one call, so all of them are left out of their parent's Consolidated Line of Business
// (a per-record subflow only leaves out itself). Builds the value the same way as
// Recalculate_Consolidated_LOB: unique values sorted by Line of Business, joined with "; ".
// Without sharing to match the record-triggered flow, which runs in system context.
public without sharing class ConsolidatedLobDeleteAction {

    public class Request {
        @InvocableVariable(required=true)
        public Id parentAccountId;

        @InvocableVariable(required=true)
        public Id deletedAccountId;
    }

    @InvocableMethod(label='Recalculate Consolidated LOB On Delete'
        description='Recalculates the parent Account Consolidated Line of Business without the Branch Accounts being deleted')
    public static void recalculate(List<Request> requests) {
        Set<Id> parentIds = new Set<Id>();
        Set<Id> deletedIds = new Set<Id>();
        for (Request req : requests) {
            parentIds.add(req.parentAccountId);
            deletedIds.add(req.deletedAccountId);
        }

        Map<Id, List<String>> lobsByParent = new Map<Id, List<String>>();
        for (Id parentId : parentIds) {
            lobsByParent.put(parentId, new List<String>());
        }
        for (Account branch : [
            SELECT ParentId, Line_of_Business__c
            FROM Account
            WHERE ParentId IN :parentIds
                AND Record_Type_Name__c = 'Branch'
                AND Line_of_Business__c != null
                AND Id NOT IN :deletedIds
            ORDER BY Line_of_Business__c
        ]) {
            List<String> lobs = lobsByParent.get(branch.ParentId);
            if (!lobs.contains(branch.Line_of_Business__c)) {
                lobs.add(branch.Line_of_Business__c);
            }
        }

        List<Account> parentsToUpdate = new List<Account>();
        for (Account parent : [
            SELECT Id, Consolidated_Line_of_Business__c
            FROM Account
            WHERE Id IN :parentIds AND Id NOT IN :deletedIds
        ]) {
            List<String> lobs = lobsByParent.get(parent.Id);
            String consolidated = lobs.isEmpty() ? null : String.join(lobs, '; ');
            if (consolidated != parent.Consolidated_Line_of_Business__c) {
                parentsToUpdate.add(new Account(Id = parent.Id, Consolidated_Line_of_Business__c = consolidated));
            }
        }
        update parentsToUpdate;
    }
}