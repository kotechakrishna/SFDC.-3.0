public class RedirectController {
    
    public pagereference openlink(){
        
        PageReference pageRef = new PageReference('https://www.amazon.com');
        
        pageRef .setRedirect(false);
        
        return pageRef ;
        
    }
    
}