FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY InscryptionBlazor/InscryptionBlazor.csproj InscryptionBlazor/
COPY InscryptionBlazor.Client/InscryptionBlazor.Client.csproj InscryptionBlazor.Client/
RUN dotnet restore InscryptionBlazor/InscryptionBlazor.csproj
COPY InscryptionBlazor/ InscryptionBlazor/
COPY InscryptionBlazor.Client/ InscryptionBlazor.Client/
RUN dotnet publish InscryptionBlazor/InscryptionBlazor.csproj -c Release -o /app/publish --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app
COPY --from=build /app/publish/ ./
ENV ASPNETCORE_URLS=http://+:8080
EXPOSE 8080
ENTRYPOINT ["dotnet", "InscryptionBlazor.dll"]
