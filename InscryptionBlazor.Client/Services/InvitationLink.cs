namespace InscryptionBlazor.Client.Services;

public static class InvitationLink
{
    public static string? Read(string url)
    {
        var fragment = new Uri(url).Fragment;
        const string prefix = "#invite=";
        if (!fragment.StartsWith(prefix, StringComparison.Ordinal)) return null;
        var token = fragment[prefix.Length..];
        return token.Length == 43 && token.All(c => char.IsAsciiLetterOrDigit(c) || c is '-' or '_') ? token : null;
    }
}
