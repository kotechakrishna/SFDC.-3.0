/**
 * Resolves Account approvers from the User Matrix, called by the Before_Account_Save flow.
 *
 * Queries active User_Matrix__c rows with ObjectName = Account for the given LOB and Country.
 * - Exactly 1 row  → returns its Approver 1 / 2 / 3.
 * - 0 or 2+ rows   → falls back to the running user's manager as Approver 1.
 *
 * Runs without sharing so every user can read the matrix.
 */
public without sharing class AccountApproverService {

    public class Request {
        @InvocableVariable(required=true) public String country;
        @InvocableVariable(required=true) public String lob;
    }

    public class Result {
        @InvocableVariable public Id approver1;
        @InvocableVariable public Id approver2;
        @InvocableVariable public Id approver3;
    }

    @InvocableMethod(label='Resolve Account Approvers' description='Finds the approval matrix row for an Account. Falls back to the running user manager when 0 or 2+ rows match.' category='Approval')
    public static List<Result> resolve(List<Request> requests) {
        List<Result> results = new List<Result>();
        for (Request req : requests) {
            results.add(resolveOne(req));
        }
        return results;
    }

    private static Result resolveOne(Request req) {
        Result res = new Result();
        if (String.isBlank(req.country) || String.isBlank(req.lob)) {
            return res;
        }
        List<User_Matrix__c> rows = [
            SELECT Approver1__c, Approver2__c, Approver3__c
            FROM User_Matrix__c
            WHERE ObjectName__c = 'Account' AND IsActive__c = true
              AND LOB__c = :req.lob AND Country__c = :req.country
        ];
        if (rows.size() == 1) {
            res.approver1 = rows[0].Approver1__c;
            res.approver2 = rows[0].Approver2__c;
            res.approver3 = rows[0].Approver3__c;
            return res;
        }
        // 0 or 2+ rows: fall back to running user's manager
        Id managerId = [SELECT ManagerId FROM User WHERE Id = :UserInfo.getUserId()].ManagerId;
        if (managerId != null) {
            res.approver1 = managerId;
        }
        return res;
    }
}