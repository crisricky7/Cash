namespace Cash.Domain;

/// <summary>The request is not valid. The API answers 400.</summary>
public class InvalidRequestException(string message) : Exception(message);

/// <summary>The request contradicts the current data. The API answers 409.</summary>
public class ConflictException(string message) : Exception(message);

/// <summary>The person is signed in but may not do this.</summary>
public class ForbiddenException(string message) : Exception(message);
