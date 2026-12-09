/**
 * Account UFRS-29: flow bridge for the "Send To Finance" button. Thin wrapper over
 * SalesRecommendationNotifier.sendManual, which holds the gate (US/Canada Sold-To Branch, approved, edit access),
 * recipients, attachments and logging. Returns success/message instead of throwing so the flow can show the outcome.
 */
public with sharing class SendToFinanceAction {

    public class Request {
        @InvocableVariable(required=true)
        public Id recordId;
    }

    public class Result {
        @InvocableVariable
        public Boolean success;
        @InvocableVariable
        public String message;
    }

    @InvocableMethod(label='Send To Finance' description='Manually send the Sales Recommendation / customer documents email to Finance' category='Account')
    public static List<Result> send(List<Request> requests) {
        List<Result> results = new List<Result>();
        if (requests == null) {
            return results;
        }
        for (Request r : requests) {
            Result res = new Result();
            try {
                SalesRecommendationNotifier.ManualResult m = SalesRecommendationNotifier.sendManual(r == null ? null : r.recordId);
                res.success = m.success;
                res.message = m.message;
            } catch (Exception e) {
                res.success = false;
                res.message = 'The email could not be sent to Finance. Please try again or contact your administrator.';
            }
            results.add(res);
        }
        return results;
    }
}