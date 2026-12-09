public with sharing class EmailExtractor {

    // This class will be used to pass input parameters to the invocable method
    public class Request {
        @InvocableVariable(required=true)
        public String inputString;
    }

    // This class will be used to return output from the invocable method
    public class Response {
        @InvocableVariable
        public List<String> emails;
    }

    @InvocableMethod(label='Extract Emails' description='Extracts email addresses from a given string')
    public static List<Response> extractEmails(List<Request> requests) {
        List<Response> responses = new List<Response>();
        
        for (Request req : requests) {
            Response res = new Response();
            res.emails = extractEmailsFromString(req.inputString);
            responses.add(res);
        }
        
        return responses;
    }

    // Helper method to extract multiple emails from the input string using regular expressions
    private static List<String> extractEmailsFromString(String input) {
        List<String> emailList = new List<String>();
        // Regular expression pattern for matching an email address
        Pattern emailPattern = Pattern.compile('[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}');
        Matcher matcher = emailPattern.matcher(input);
        
        // Find all email addresses in the string
        while (matcher.find()) {
            emailList.add(matcher.group());
        }

        return emailList;
    }
}