import javax.swing.UIManager;

/**
 * Minimal reproducer for the GTK look-and-feel failure seen with the JetBrains
 * Runtime inside a proot. Compile and run with the JDK you want to test:
 *
 *   javac GtkLafTest.java
 *   java -Djdk.gtk.version=3 -Djdk.gtk.verbose=true GtkLafTest
 *
 * Expected on a healthy JDK:
 *   Looking for GTK3 library...
 *   GTK3 library loaded.
 *   RESULT: GTK_LAF_OK
 */
public class GtkLafTest {
    public static void main(String[] args) {
        System.out.println("java.version=" + System.getProperty("java.version"));
        System.out.println("java.vm.vendor=" + System.getProperty("java.vm.vendor"));
        System.out.println("jdk.gtk.version=" + System.getProperty("jdk.gtk.version"));
        try {
            UIManager.setLookAndFeel("com.sun.java.swing.plaf.gtk.GTKLookAndFeel");
            System.out.println("RESULT: GTK_LAF_OK");
        } catch (Throwable t) {
            System.out.println("RESULT: GTK_LAF_FAIL");
            System.out.println("  " + t);
        }
        System.exit(0);
    }
}
